# Reads Caddy's access logs for the public domains and checks their requests
# with AppSec, sending alerts to sandshrew's LAPI, whose firewall bouncer bans
# at the edge. moltres's own firewall bouncer covers what reaches it directly.
{config, ...}: let
  cfg = config.services.crowdsec;
  bouncer = "crowdsec-firewall-bouncer";
in {
  sops = {
    secrets = {
      # sandshrew registers this machine with it (hosts/sandshrew/services/crowdsec)
      crowdsec-password = {
        format = "yaml";
        sopsFile = ./crowdsec.sops.yaml;
        key = "password";
      };
      # sandshrew's tailnet address; a key taken from a dotenv file would
      # keep its `NAME=` prefix
      crowdsec-lapi-url = {
        format = "yaml";
        sopsFile = ./crowdsec.sops.yaml;
        key = "lapi_url";
      };
      # sandshrew registers the bouncer with the same key
      crowdsec-firewall-bouncer-key = {
        format = "yaml";
        sopsFile = ./crowdsec.sops.yaml;
        key = "firewall_bouncer_key";
        restartUnits = ["${bouncer}.service"];
      };
    };
    templates.crowdsec-firewall-bouncer-env = {
      content = "CROWDSEC_LAPI_URL=${config.sops.placeholder.crowdsec-lapi-url}\n";
      restartUnits = ["${bouncer}.service"];
    };
    templates.crowdsec-lapi-credentials = {
      content = ''
        url: ${config.sops.placeholder.crowdsec-lapi-url}
        login: ${cfg.name}
        password: ${config.sops.placeholder.crowdsec-password}
      '';
      owner = cfg.user;
      restartUnits = ["crowdsec.service"];
    };
  };

  services.crowdsec = {
    enable = true;
    autoUpdateService = true;
    hub = {
      # syslog-logs splits journal lines before the caddy parser sees them
      collections = [
        "crowdsecurity/linux"
        "crowdsecurity/caddy"
        "crowdsecurity/appsec-virtual-patching"
        "crowdsecurity/appsec-generic-rules"
      ];
      parsers = [
        "crowdsecurity/whitelists"
        # Seerr's API, which its pages call once per title, looks like crawling
        "crowdsecurity/jellyseerr-whitelist"
      ];
    };
    settings = {
      config = {
        api = {
          server.enable = false;
          client.credentials_path = config.sops.templates.crowdsec-lapi-credentials.path;
        };
        # for the web UI (../crowdsec-web-ui), next to sandshrew's
        prometheus = {
          enabled = true;
          level = "full";
          listen_addr = "0.0.0.0";
          listen_port = 6060;
        };
      };
      acquisitions = [
        {
          source = "journalctl";
          journalctl_filter = ["CONTAINER_NAME=caddy"];
          # each line carries the container's syslog identifier, which the
          # caddy parser matches on
          labels.type = "syslog";
        }
        # Caddy's bouncer sends each request to the public domains here
        {
          source = "appsec";
          listen_addr = "0.0.0.0:7422";
          appsec_configs = ["crowdsecurity/appsec-default"];
          labels.type = "appsec";
        }
      ];
    };
  };

  # bans from sandshrew's LAPI for Plex, whose port the router forwards here
  services.crowdsec-firewall-bouncer = {
    enable = true;
    # the module registers with the local LAPI, which moltres doesn't run
    registerBouncer.enable = false;
    secrets.apiKeyPath = config.sops.secrets.crowdsec-firewall-bouncer-key.path;
    # the bouncer expands environment variables in its config
    settings.api_url = "\${CROWDSEC_LAPI_URL}";
  };
  systemd.services.${bouncer}.serviceConfig = {
    EnvironmentFile = config.sops.templates.crowdsec-firewall-bouncer-env.path;
    # the bouncer exits when sandshrew's LAPI is unreachable at start
    Restart = "on-failure";
    RestartSec = 60;
  };

  networking.firewall.interfaces.${config.lib.quadlet.bridgeInterfaces}.allowedTCPPorts = [7422 6060];
  persist.directories = ["/var/lib/crowdsec"];
}
