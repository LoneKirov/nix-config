{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.lib.quadlet) mkContainer userBind;
  inherit (config.virtualisation.quadlet) builds containers networks;
  keys = ["sonarr_api_key" "radarr_api_key"];
  # Seerr's CSRF protection rejects API writes that lack its cookie, even with
  # an API key, so the servers' keys are set in settings.json instead. Only
  # existing servers are updated, since they need profiles and folders picked
  # in Seerr's UI.
  setApiKeys = pkgs.writeShellApplication {
    name = "seerr-set-api-keys";
    runtimeInputs = [pkgs.jq];
    text = ''
      settings=/srv/arr/seerr/settings.json
      [ -f "$settings" ] || exit 0
      SONARR_API_KEY=$(<"$CREDENTIALS_DIRECTORY/sonarr_api_key")
      RADARR_API_KEY=$(<"$CREDENTIALS_DIRECTORY/radarr_api_key")
      export SONARR_API_KEY RADARR_API_KEY
      updated=$(jq '
        (.sonarr[] |= (.hostname = "sonarr" | .port = 8989 | .useSsl = false | .apiKey = $ENV.SONARR_API_KEY))
        | (.radarr[] |= (.hostname = "radarr" | .port = 7878 | .useSsl = false | .apiKey = $ENV.RADARR_API_KEY))
      ' "$settings")
      # writing through the existing file keeps its owner
      printf '%s\n' "$updated" >"$settings"
    '';
  };
in {
  sops.secrets = lib.genAttrs (map (key: "arr/${key}") keys) (_: {
    restartUnits = ["seerr.service"];
  });
  virtualisation.quadlet.builds.seerr.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.seerr = mkContainer {
    unitConfig = {
      Description = "Seerr - Media Library Manager";
      Requires = with containers; [
        sonarr.ref
        radarr.ref
      ];
    };
    serviceConfig = {
      LoadCredential = map (key: "${key}:${config.sops.secrets."arr/${key}".path}") keys;
      ExecStartPre = lib.getExe setApiKeys;
    };
    containerConfig = {
      image = builds.seerr.ref;
      networks = [networks.arr.ref];
      environments = {
        TZ = config.time.timeZone;
      };
      volumes = [
        (userBind "/srv/arr/seerr" "/app/config")
      ];
      healthCmd = "wget --no-verbose --tries=1 --spider http://localhost:5055/api/v1/status || exit 1";
      healthInterval = "15s";
      healthTimeout = "3s";
      healthStartPeriod = "20s";
      healthRetries = 3;
    };
  };

  services.caddy-podman.virtualHosts."seerr.kanto.casa" = ''
    reverse_proxy seerr:5055
  '';
}
