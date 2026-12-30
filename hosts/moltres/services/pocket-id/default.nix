{
  config,
  lib,
  ...
}: let
  # must be in host.publicDomains, or sandshrew won't forward it
  webfingerDomain = "adammill.dev";
in {
  config = {
    sops.secrets.pocket-id = {
      format = "dotenv";
      sopsFile = ./pocket-id.sops.env;
      key = "";
      restartUnits = ["pocket-id.service"];
    };
    virtualisation.quadlet = let
      inherit (config.virtualisation.quadlet) builds networks volumes;
    in {
      volumes.pocket-id = {};
      volumes.pocket-id-cache = {};
      builds.pocket-id.buildConfig.file = "${./Containerfile}";
      containers.pocket-id = config.lib.quadlet.mkContainer {
        unitConfig = {
          Description = "Pocket ID OIDC Provider";
        };
        containerConfig = {
          image = builds.pocket-id.ref;
          networks = with networks; [caddy.ref];
          environmentFiles = [config.sops.secrets.pocket-id.path];
          environments = {
            APP_URL = "https://pocket-id.kanto.casa";
            TRUST_PROXY = "true";
            MAXMIND_LICENSE_KEY = "";
          };
          volumes = [
            "${volumes.pocket-id.ref}:/app/data:idmap"
            "${volumes.pocket-id-cache.ref}:/app/cache:idmap"
          ];
          healthCmd = ''["/app/pocket-id", "healthcheck"]'';
          healthInterval = "1m30s";
          healthTimeout = "5s";
          healthStartPeriod = "10s";
          healthRetries = 2;
        };
      };
    };
    services.caddy-podman.virtualHosts."pocket-id.kanto.casa" = ''
      reverse_proxy pocket-id:1411
    '';
    # Tailscale finds the OIDC issuer for these logins here
    services.caddy-podman.virtualHosts.${webfingerDomain} = ''
      @webfinger {
        path /.well-known/webfinger
        expression `{query.resource}.matches(r"(?i)^acct:[a-z0-9._+-]+@${lib.escapeRegex webfingerDomain}$")`
      }
      handle @webfinger {
        header Content-Type application/jrd+json
        header Access-Control-Allow-Origin *
        respond `{"subject":"{query.resource}","links":[{"rel":"http://openid.net/specs/connect/1.0/issuer","href":"https://pocket-id.kanto.casa"}]}`
      }
      respond 404
    '';
  };
}
