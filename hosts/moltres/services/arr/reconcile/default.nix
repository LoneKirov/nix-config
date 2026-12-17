{
  config,
  lib,
  pkgs,
  ...
}: let
  keys = [
    "sonarr_api_key"
    "radarr_api_key"
    "prowlarr_api_key"
    "sabnzbd_api_key"
    "qbittorrent_username"
    "qbittorrent_password"
  ];
  apps = map (name: "${name}.service") ["sonarr" "radarr" "prowlarr"];
  reconcile = pkgs.writeShellApplication {
    name = "arr-reconcile";
    runtimeInputs = [pkgs.curl pkgs.jq config.virtualisation.podman.package];
    text = builtins.readFile ./reconcile.sh;
    # the single-quoted $ENV references are jq's
    excludeShellChecks = ["SC2016"];
  };
in {
  sops.secrets = lib.genAttrs (map (key: "arr/${key}") keys) (name: {
    format = "yaml";
    sopsFile = ../arr.sops.yaml;
    key = lib.removePrefix "arr/" name;
    restartUnits = ["arr-reconcile.service"];
  });

  # Requires restarts this along with any of the apps, whose addresses and
  # settings may then be new
  systemd.services.arr-reconcile = {
    description = "Connect the arr apps to each other with the keys in sops";
    wantedBy = ["multi-user.target"];
    requires = apps;
    after = apps;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.getExe reconcile;
      LoadCredential = map (key: "${key}:${config.sops.secrets."arr/${key}".path}") keys;
    };
  };
}
