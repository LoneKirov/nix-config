{config, ...}: let
  inherit (config.virtualisation.quadlet) builds networks volumes;
in {
  virtualisation.quadlet = {
    volumes.tautulli = {};
    builds.tautulli.buildConfig.file = "${./Containerfile}";
    containers.tautulli = config.lib.quadlet.mkContainer {
      unitConfig = {
        Description = "Tautulli - Plex Monitoring";
      };
      containerConfig = {
        image = builds.tautulli.ref;
        networks = [networks.caddy.ref];
        environments = config.lib.quadlet.userEnv;
        volumes = [
          "${volumes.tautulli.ref}:/config:idmap"
        ];
        healthCmd = "curl -fsS -o /dev/null http://localhost:8181/status || exit 1";
        healthInterval = "1m";
        healthTimeout = "5s";
        healthStartPeriod = "1m";
        healthRetries = 3;
      };
    };
  };

  services.caddy-podman.virtualHosts."tautulli.kanto.casa" = ''
    import reverse_proxy_with_auth tautulli:8181
  '';
}
