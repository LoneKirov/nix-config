# the passthrough never sees HTTP, so this is mostly for the community blocklist
{config, ...}: let
  cfg = config.services.crowdsec;
  webUiMachine = "crowdsec-web-ui";
in {
  sops.secrets.crowdsec-web-ui = {
    format = "yaml";
    sopsFile = ./crowdsec-web-ui.sops.yaml;
    key = "password";
    restartUnits = ["crowdsec-web-ui-machine.service"];
  };

  services = {
    crowdsec = {
      enable = true;
      autoUpdateService = true;
      # sshd, plus the syslog parser its journal lines go through first
      hub.collections = ["crowdsecurity/linux"];
      # LAPI and metrics are for moltres's web UI over the tailnet; the
      # firewall keeps them off the public interface
      settings.config = {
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
    };
    crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = true;
      settings.api_url = "http://127.0.0.1:8080";
    };
  };

  # the module registers only the local agent's machine
  systemd.services.crowdsec-web-ui-machine = {
    description = "Register moltres's CrowdSec web UI as a LAPI machine";
    wantedBy = ["multi-user.target"];
    after = ["crowdsec-setup.service"];
    wants = ["crowdsec-setup.service"];
    path = [cfg.package];
    # cscli reads a password only from its flag or a terminal prompt
    script = ''
      cscli machines add ${webUiMachine} --force --file /dev/null \
        --password "$(< "$CREDENTIALS_DIRECTORY/password")"
    '';
    serviceConfig = {
      Type = "oneshot";
      User = cfg.user;
      Group = cfg.group;
      DynamicUser = true;
      ReadWritePaths = ["/var/lib/crowdsec"];
      LoadCredential = "password:${config.sops.secrets.crowdsec-web-ui.path}";
      PrivateDevices = true;
      ProtectHome = true;
      ProtectProc = "invisible";
    };
  };

  persist.directories = [
    "/var/lib/crowdsec"
    "/var/lib/crowdsec-firewall-bouncer-register"
  ];
}
