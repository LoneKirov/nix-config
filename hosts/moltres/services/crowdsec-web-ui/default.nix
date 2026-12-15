{config, ...}: {
  config = {
    # sandshrew's LAPI and Prometheus endpoints, and the password it registers
    # this login with (modules/nixos/crowdsec)
    sops.templates.crowdsec-web-ui = {
      content = ''
        CONFIG_INSTANCE_LAPI_URL=${config.lib.crowdsec.lapiUrl}
        CONFIG_INSTANCE_LAPI_AUTH_PASSWORD=${config.sops.placeholder."crowdsec/web_ui_password"}
        CONFIG_INSTANCE_METRICS_URL=http://${config.sops.placeholder."crowdsec/lapi_address"}:6060/metrics
      '';
      restartUnits = ["crowdsec-web-ui.service"];
    };
    virtualisation.quadlet = let
      inherit (config.virtualisation.quadlet) builds networks volumes;
    in {
      volumes.crowdsec-web-ui = {};
      builds.crowdsec-web-ui.buildConfig.file = "${./Containerfile}";
      containers.crowdsec-web-ui = config.lib.quadlet.mkContainer {
        unitConfig = {
          Description = "CrowdSec web UI";
        };
        containerConfig = {
          image = builds.crowdsec-web-ui.ref;
          networks = with networks; [caddy.ref];
          environmentFiles = [config.sops.templates.crowdsec-web-ui.path];
          environments = {
            CONFIG_INSTANCE_LAPI_AUTH_USERNAME = "crowdsec-web-ui";
            # Caddy authenticates every request against Pocket ID
            CONFIG_AUTH_ENABLED = "false";
            CONFIG_UPDATES_ENABLED = "false";
            # metrics 0, sandshrew's LAPI, comes from the template
            CONFIG_INSTANCES_0_METRICS_0_NAME = "sandshrew";
            CONFIG_INSTANCES_0_METRICS_1_NAME = "moltres";
            CONFIG_INSTANCES_0_METRICS_1_URL = "http://host.containers.internal:6060/metrics";
          };
          volumes = [
            "${volumes.crowdsec-web-ui.ref}:/app/data:idmap"
          ];
          # podman builds OCI images, which drop the upstream HEALTHCHECK
          healthCmd = ''["node", "/app/dist/server/healthcheck.js"]'';
          healthInterval = "1m";
          healthTimeout = "5s";
          healthStartPeriod = "30s";
          healthRetries = 3;
        };
      };
    };
    services.caddy-podman.virtualHosts."crowdsec.kanto.casa" = ''
      import reverse_proxy_with_auth crowdsec-web-ui:3000
    '';
  };
}
