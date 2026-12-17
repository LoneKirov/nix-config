{config, ...}: let
  inherit (config.lib.quadlet) mkContainer userBind userEnv;
  inherit (config.virtualisation.quadlet) builds containers networks;
in {
  sops.templates.radarr = {
    content = "RADARR__AUTH__APIKEY=${config.sops.placeholder."arr/radarr_api_key"}\n";
    restartUnits = ["radarr.service"];
  };
  virtualisation.quadlet.builds.radarr.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.radarr = mkContainer {
    unitConfig = {
      Description = "Radarr - Movies";
      Requires = with containers; [
        qbittorrent.ref
        sabnzbd.ref
      ];
    };
    containerConfig = {
      image = builds.radarr.ref;
      networks = [networks.arr.ref];
      environments = userEnv;
      environmentFiles = [config.sops.templates.radarr.path];
      volumes = [
        (userBind "/srv/arr/radarr" "/config")
        (userBind "/srv/arr/data" "/data")
      ];
      healthCmd = "curl -fsS -o /dev/null http://localhost:7878/ping || exit 1";
      healthInterval = "1m";
      healthTimeout = "5s";
      healthStartPeriod = "1m";
      healthRetries = 3;
    };
  };

  services.caddy-podman.virtualHosts."radarr.kanto.casa" = ''
    import reverse_proxy_with_auth radarr:7878
  '';
}
