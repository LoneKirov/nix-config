# sandshrew's LAPI holds the decisions its firewall bouncer enforces: the
# community blocklist, sshd's own alerts, and HTTP alerts from moltres, where
# the TLS that the passthrough forwards unopened ends
{
  config,
  lib,
  ...
}: let
  cfg = config.services.crowdsec;
  # LAPI logins for moltres, by machine name
  machines = {
    crowdsec-web-ui = ./crowdsec-web-ui.sops.yaml;
    moltres = ./crowdsec-moltres.sops.yaml;
  };
  # moltres's bouncers, by name, with their keys in crowdsec-moltres.sops.yaml
  bouncers = {
    moltres-caddy = "bouncer_key";
    moltres-firewall = "firewall_bouncer_key";
  };

  register = {
    description,
    secret,
    script,
  }: {
    inherit description script;
    wantedBy = ["multi-user.target"];
    after = ["crowdsec-setup.service"];
    wants = ["crowdsec-setup.service"];
    path = [cfg.package];
    serviceConfig = {
      Type = "oneshot";
      User = cfg.user;
      Group = cfg.group;
      DynamicUser = true;
      ReadWritePaths = ["/var/lib/crowdsec"];
      LoadCredential = "secret:${secret}";
      PrivateDevices = true;
      ProtectHome = true;
      ProtectProc = "invisible";
    };
  };
in {
  sops = {
    secrets =
      lib.mapAttrs' (name: sopsFile:
        lib.nameValuePair "crowdsec-machine-${name}" {
          format = "yaml";
          inherit sopsFile;
          key = "password";
          restartUnits = ["crowdsec-machine-${name}.service"];
        })
      machines
      // lib.mapAttrs' (name: key:
        lib.nameValuePair "crowdsec-bouncer-${name}" {
          format = "yaml";
          sopsFile = ./crowdsec-moltres.sops.yaml;
          inherit key;
          restartUnits = ["crowdsec-bouncer-${name}.service"];
        })
      bouncers;
    # the Discord webhook from modules/nixos/notify. crowdsec expands
    # environment variables in notification configs, keeping it out of the store.
    templates.crowdsec-discord = {
      content = "CROWDSEC_DISCORD_WEBHOOK=${config.sops.placeholder.discord-webhook}";
      restartUnits = ["crowdsec.service"];
    };
  };

  services = {
    crowdsec = {
      enable = true;
      autoUpdateService = true;
      # sshd, plus the syslog parser its journal lines go through first
      hub.collections = ["crowdsecurity/linux"];
      # LAPI and metrics are for moltres over the tailnet; the firewall keeps
      # them off the public interface
      settings = {
        config = {
          api.server = {
            listen_uri = "0.0.0.0:8080";
            # lets the web UI delete alerts. All of Tailscale's range, since the
            # tailnet ACL already admits only moltres to these ports.
            trusted_ips = ["127.0.0.1" "::1" "100.64.0.0/10"];
            # crowdsec-setup can only write under data_dir
            online_client.credentials_path = "${cfg.settings.config.config_paths.data_dir}/online_api_credentials.yaml";
          };
          prometheus = {
            enabled = true;
            level = "full";
            listen_addr = "0.0.0.0";
            listen_port = 6060;
          };
        };
        notifications = [
          {
            type = "http";
            name = "discord";
            log_level = "info";
            # one message for everything in a burst
            group_wait = "5m";
            method = "POST";
            url = "\${CROWDSEC_DISCORD_WEBHOOK}";
            headers."Content-Type" = "application/json";
            # Discord rejects messages over 2000 characters. Every field here
            # comes from CrowdSec, not the request, so none needs JSON escaping.
            format = ''
              {"content": "**CrowdSec**{{ range $i, $alert := . }}{{ if lt $i 15 }}\n{{ if eq $alert.Kind "waf" }}AppSec block{{ else }}ban{{ with $alert.Decisions }} {{ (index . 0).Duration }}{{ end }}{{ end }}: {{ $alert.Source.IP }} {{ $alert.Source.Cn }} {{ $alert.GetScenario }} ({{ $alert.MachineID }}){{ end }}{{ end }}{{ if gt (len .) 15 }}\n…and {{ sub (len .) 15 }} more{{ end }}"}
            '';
          }
        ];
        profiles = let
          # 4h for a first ban, 4h more for each in the last month, up to a week.
          # The count includes community blocklist decisions covering the IP.
          ban = {
            decisions = [
              {
                type = "ban";
                duration = "4h";
              }
            ];
            duration_expr = "Sprintf('%dh', min(GetDecisionsSinceCount(Alert.GetValue(), '30d') + 1, 42) * 4)";
            notifications = ["discord"];
            on_success = "break";
          };
        in [
          # blocks in Caddy without a ban, which LAN and tailnet clients get too
          {
            name = "appsec_block";
            filters = ["Alert.Kind == 'waf'"];
            notifications = ["discord"];
            on_success = "break";
          }
          (ban
            // {
              name = "ip_remediation";
              filters = ["Alert.Remediation == true && Alert.GetScope() == 'Ip'"];
            })
          (ban
            // {
              name = "range_remediation";
              filters = ["Alert.Remediation == true && Alert.GetScope() == 'Range'"];
            })
        ];
      };
    };
    crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = true;
      settings.api_url = "http://127.0.0.1:8080";
    };
  };

  # the module registers only the local agent's machine and bouncer
  systemd.services =
    lib.mapAttrs' (name: _:
      lib.nameValuePair "crowdsec-machine-${name}" (register {
        description = "Register ${name} as a CrowdSec LAPI machine";
        secret = config.sops.secrets."crowdsec-machine-${name}".path;
        # cscli reads a password only from its flag or a terminal prompt
        script = ''
          cscli machines add ${name} --force --file /dev/null \
            --password "$(< "$CREDENTIALS_DIRECTORY/secret")"
        '';
      }))
    machines
    // lib.mapAttrs' (name: _:
      lib.nameValuePair "crowdsec-bouncer-${name}" (register {
        description = "Register ${name} as a CrowdSec bouncer";
        secret = config.sops.secrets."crowdsec-bouncer-${name}".path;
        # `bouncers add` refuses an existing name, so a changed key replaces it
        script = ''
          cscli bouncers delete ${name} >/dev/null 2>&1 || true
          cscli bouncers add ${name} --key "$(< "$CREDENTIALS_DIRECTORY/secret")" >/dev/null
        '';
      }))
    bouncers
    // {
      crowdsec.serviceConfig.EnvironmentFile = config.sops.templates.crowdsec-discord.path;
    };

  persist.directories = [
    "/var/lib/crowdsec"
    "/var/lib/crowdsec-firewall-bouncer-register"
  ];
}
