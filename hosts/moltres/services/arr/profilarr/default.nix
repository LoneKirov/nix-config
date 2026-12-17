{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.lib.quadlet) containerGid mkContainer userBind userEnv;
  inherit (config.virtualisation.quadlet) builds containers networks;
  keys = ["sonarr_api_key" "radarr_api_key"];
  # Profilarr's API can't change an instance's key, so it's set in the
  # database. sqlite runs as the data's owner so that the journal files it
  # creates stay writable by Profilarr.
  setApiKeys = pkgs.writeShellApplication {
    name = "profilarr-set-api-keys";
    runtimeInputs = [pkgs.gnused pkgs.sqlite pkgs.util-linux];
    text = ''
      db=/srv/arr/profilarr/data/profilarr.db
      [ -f "$db" ] || exit 0
      quoted() { sed "s/'/'''/g" <"$CREDENTIALS_DIRECTORY/$1"; }
      {
        printf "UPDATE arr_instances SET api_key = '%s' WHERE type = 'sonarr';\n" "$(quoted sonarr_api_key)"
        printf "UPDATE arr_instances SET api_key = '%s' WHERE type = 'radarr';\n" "$(quoted radarr_api_key)"
      } | setpriv --reuid=${toString config.users.users.${config.user.username}.uid} --regid=${containerGid} --clear-groups sqlite3 -bail "$db"
    '';
  };
in {
  sops.secrets = lib.genAttrs (map (key: "arr/${key}") keys) (_: {
    restartUnits = ["profilarr.service"];
  });
  virtualisation.quadlet.builds.profilarr.buildConfig.file = "${./Containerfile}";
  virtualisation.quadlet.containers.profilarr = mkContainer {
    unitConfig = {
      Description = "Profilarr - Indexer management";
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
      image = builds.profilarr.ref;
      networks = [networks.arr.ref];
      environments =
        userEnv
        // {
          AUTH = "off";
          ORIGIN = "https://profilarr.kanto.casa";
        };
      volumes = [
        (userBind "/srv/arr/profilarr" "/config")
      ];
      healthCmd = "curl -fsS -o /dev/null http://localhost:6868/api/v1/health || exit 1";
      healthInterval = "1m";
      healthTimeout = "5s";
      healthStartPeriod = "1m";
      healthRetries = 3;
    };
  };

  services.caddy-podman.virtualHosts."profilarr.kanto.casa" = ''
    import reverse_proxy_with_auth profilarr:6868
  '';
}
