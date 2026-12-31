# sandshrew's LAPI holds the decisions its firewall bouncer enforces: the
# community blocklist, sshd's own alerts, and HTTP alerts from moltres, where
# the TLS that the passthrough forwards unopened ends
{
  config,
  lib,
  ...
}: let
  cfg = config.services.crowdsec;
  # moltres's LAPI logins and bouncers, by name, with their key in
  # secrets/crowdsec.sops.yaml (modules/nixos/crowdsec)
  machines = {
    crowdsec-web-ui = "web_ui_password";
    moltres = "moltres_password";
  };
  bouncers = {
    moltres-caddy = "moltres_caddy_bouncer_key";
    moltres-firewall = "moltres_firewall_bouncer_key";
  };
  unit = kind: name: "crowdsec-${kind}-${name}";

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
      lib.mapAttrs' (name: key:
        lib.nameValuePair "crowdsec/${key}" {restartUnits = ["${unit "machine" name}.service"];})
      machines
      // lib.mapAttrs' (name: key:
        lib.nameValuePair "crowdsec/${key}" {restartUnits = ["${unit "bouncer" name}.service"];})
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
            # One message for everything in a burst. group_threshold is also the
            # most alerts per message, and defaults to 1.
            group_wait = "5m";
            group_threshold = 100;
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
          previousBans = "GetDecisionsSinceCount(Alert.GetValue(), '30d')";
          # 4h for a first ban, then a day, a week and a month by the number of
          # decisions in the last month. The count includes community blocklist
          # decisions covering the IP.
          ban = {
            decisions = [
              {
                type = "ban";
                duration = "4h";
              }
            ];
            duration_expr = "Sprintf('%dh', [4, 24, 168, 720][min(${previousBans}, 3)])";
          };
          # addresses the whitelists keep from being banned
          internal = lib.concatMapStringsSep " || " (range: "IpInRange(Alert.GetValue(), '${range}')") [
            "10.0.0.0/8"
            "172.16.0.0/12"
            "192.168.0.0/16"
            "100.64.0.0/10"
            "fc00::/7"
          ];
        in [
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
          # Scanners get blocked and banned all day, so this leaves out AppSec
          # blocks from the internet and bans shorter than a week. Any one
          # filter is enough.
          {
            name = "discord";
            filters = [
              "Alert.Kind == 'waf' && (${internal})"
              "Alert.Remediation == true && ${previousBans} >= 2"
            ];
            notifications = ["discord"];
          }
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
    lib.mapAttrs' (name: key:
      lib.nameValuePair (unit "machine" name) (register {
        description = "Register ${name} as a CrowdSec LAPI machine";
        secret = config.sops.secrets."crowdsec/${key}".path;
        # cscli reads a password only from its flag or a terminal prompt
        script = ''
          cscli machines add ${name} --force --file /dev/null \
            --password "$(< "$CREDENTIALS_DIRECTORY/secret")"
        '';
      }))
    machines
    // lib.mapAttrs' (name: key:
      lib.nameValuePair (unit "bouncer" name) (register {
        description = "Register ${name} as a CrowdSec bouncer";
        secret = config.sops.secrets."crowdsec/${key}".path;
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
