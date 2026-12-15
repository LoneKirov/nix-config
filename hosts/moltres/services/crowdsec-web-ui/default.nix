{config, ...}: {
  config = {
    # CONFIG_INSTANCE_LAPI_URL and CONFIG_INSTANCE_METRICS_URL, sandshrew's
    # LAPI and Prometheus endpoints by tailnet address, and the password
    # hosts/sandshrew/services/crowdsec registers the machine with
    sops.secrets.crowdsec-web-ui = {
      format = "dotenv";
      sopsFile = ./crowdsec-web-ui.sops.env;
      key = "";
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
          environmentFiles = [config.sops.secrets.crowdsec-web-ui.path];
          environments = {
            CONFIG_INSTANCE_LAPI_AUTH_USERNAME = "crowdsec-web-ui";
            # Caddy authenticates every request against Pocket ID
            CONFIG_AUTH_ENABLED = "false";
            CONFIG_UPDATES_ENABLED = "false";
            # metrics 0, sandshrew's LAPI, comes from the secret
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
