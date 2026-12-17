{config, ...}: let
  inherit (config.lib.quadlet) mkContainer userBind userEnv;
  inherit (config.virtualisation.quadlet) builds containers networks;
in {
  sops.templates.prowlarr = {
    content = "PROWLARR__AUTH__APIKEY=${config.sops.placeholder."arr/prowlarr_api_key"}\n";
    restartUnits = ["prowlarr.service"];
  };
  virtualisation.quadlet.builds.prowlarr.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.prowlarr = mkContainer {
    unitConfig = {
      Description = "Prowlarr - Indexer management";
      Wants = with containers; [
        sonarr.ref
        radarr.ref
        flaresolverr.ref
      ];
    };
    containerConfig = {
      image = builds.prowlarr.ref;
      networks = [networks.arr.ref];
      environments = userEnv;
      environmentFiles = [config.sops.templates.prowlarr.path];
      volumes = [
        (userBind "/srv/arr/prowlarr" "/config")
      ];
      healthCmd = "curl -fsS -o /dev/null http://localhost:9696/ping || exit 1";
      healthInterval = "1m";
      healthTimeout = "5s";
      healthStartPeriod = "1m";
      healthRetries = 3;
    };
  };

  services.caddy-podman.virtualHosts."prowlarr.kanto.casa" = ''
    import reverse_proxy_with_auth prowlarr:9696
  '';
}
