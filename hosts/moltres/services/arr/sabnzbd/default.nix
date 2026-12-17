{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.lib.quadlet) mkContainer userBind userEnv;
  # SABnzbd has no setting for its API key outside sabnzbd.ini
  setApiKey = pkgs.writeShellApplication {
    name = "sabnzbd-set-api-key";
    runtimeInputs = [pkgs.gawk];
    text = ''
      ini=/srv/arr/sabnzbd/sabnzbd.ini
      [ -f "$ini" ] || exit 0
      KEY=$(<"$CREDENTIALS_DIRECTORY/api_key")
      export KEY
      updated=$(awk '/^api_key = / { $0 = "api_key = " ENVIRON["KEY"] } 1' "$ini")
      # writing through the existing file keeps its owner
      printf '%s\n' "$updated" >"$ini"
    '';
  };
in {
  sops.secrets."arr/sabnzbd_api_key".restartUnits = ["sabnzbd.service"];
  virtualisation.quadlet.builds.sabnzbd.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.sabnzbd = mkContainer {
    unitConfig = {
      Description = "Sabnbzd - Usenet";
    };
    serviceConfig = {
      LoadCredential = "api_key:${config.sops.secrets."arr/sabnzbd_api_key".path}";
      ExecStartPre = lib.getExe setApiKey;
    };
    containerConfig = {
      image = config.virtualisation.quadlet.builds.sabnzbd.ref;
      networks = [config.virtualisation.quadlet.networks.arr.ref];
      environments = userEnv;
      volumes = [
        (userBind "/srv/arr/sabnzbd" "/config")
        (userBind "/srv/arr/data" "/data")
      ];
      healthCmd = "curl -fsS -o /dev/null http://localhost:8080/api?mode=version || exit 1";
      healthInterval = "1m";
      healthTimeout = "5s";
      healthStartPeriod = "1m";
      healthRetries = 3;
    };
  };

  services.caddy-podman.virtualHosts."sabnzbd.kanto.casa" = ''
    import reverse_proxy_with_auth sabnzbd:8080
  '';
}
