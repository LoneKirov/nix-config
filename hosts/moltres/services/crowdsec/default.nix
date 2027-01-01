# Reads Caddy's access logs for the public domains and checks their requests
# from sandshrew with AppSec, sending alerts to sandshrew's LAPI, whose firewall
# bouncer bans at the edge. moltres's own firewall bouncer covers what reaches
# it directly.
{config, ...}: let
  cfg = config.services.crowdsec;
  bouncer = "crowdsec-firewall-bouncer";
in {
  # the secrets are declared in modules/nixos/crowdsec
  sops = {
    secrets."crowdsec/moltres_firewall_bouncer_key".restartUnits = ["${bouncer}.service"];
    templates.crowdsec-firewall-bouncer-env = {
      content = "CROWDSEC_LAPI_URL=${config.lib.crowdsec.lapiUrl}\n";
      restartUnits = ["${bouncer}.service"];
    };
    templates.crowdsec-lapi-credentials = {
      content = ''
        url: ${config.lib.crowdsec.lapiUrl}
        login: ${cfg.name}
        password: ${config.sops.placeholder."crowdsec/moltres_password"}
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
      # crowdsecurity/appsec-vpatch bans only for distinct rules, so it misses
      # an IP that keeps tripping one, such as a scanner probing for .env.
      # Virtual patching rules match known exploits, so one block is enough.
      scenarios = [
        {
          type = "trigger";
          name = "kanto/appsec-vpatch-ban";
          description = "Ban IPs that trip an AppSec virtual patching rule";
          filter = "evt.Meta.log_type == 'appsec-block' && evt.Meta.rule_name startsWith 'crowdsecurity/vpatch-'";
          groupby = "evt.Meta.source_ip";
          blackhole = "1m";
          labels = {
            service = "http";
            confidence = 3;
            spoofable = 0;
            classification = ["attack.T1190"];
            label = "Blocked by CrowdSec AppSec virtual patching";
            behavior = "http:exploit";
            remediation = true;
          };
        }
      ];
      acquisitions = [
        {
          source = "journalctl";
          journalctl_filter = ["CONTAINER_NAME=caddy"];
          # each line carries the container's syslog identifier, which the
          # caddy parser matches on
          labels.type = "syslog";
        }
        # Caddy's bouncer sends requests from sandshrew for the public domains here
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
    secrets.apiKeyPath = config.sops.secrets."crowdsec/moltres_firewall_bouncer_key".path;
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
