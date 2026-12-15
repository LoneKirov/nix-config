# Reads Caddy's access logs for the public domains and checks their requests
# with AppSec, sending alerts to sandshrew's LAPI, whose firewall bouncer bans
# at the edge
{config, ...}: let
  cfg = config.services.crowdsec;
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
      # crowdsecurity/whitelists covers only the RFC 1918 ranges
      parsers.s02Enrich = [
        {
          name = "kanto/tailnet-whitelist";
          description = "Whitelist tailnet devices";
          whitelist = {
            reason = "tailnet";
            cidr = ["100.64.0.0/10" "fd7a:115c:a1e0::/48"];
          };
        }
      ];
    };
  };

  networking.firewall.interfaces.${config.lib.quadlet.bridgeInterfaces}.allowedTCPPorts = [7422 6060];
  persist.directories = ["/var/lib/crowdsec"];
}
