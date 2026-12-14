{
  config,
  lib,
  ...
}: let
  isWSL = config.host.wsl;
in {
  config = lib.mkMerge [
    {
      services.beszel.agent.enable = lib.mkDefault (! isWSL);
    }
    (lib.mkIf config.services.beszel.agent.enable {
      services.beszel.agent = {
        environment = {
          DOCKER_HOST = "unix:///run/podman/podman.sock";
          HUB_URL = lib.mkDefault "https://beszel.kanto.casa";
        };
        environmentFile = config.sops.secrets.beszel-agent.path;
        smartmon.enable = true;
      };
      systemd.services.beszel-agent.serviceConfig.SupplementaryGroups = "podman";
      sops.secrets.beszel-agent = {
        format = "dotenv";
        sopsFile = ./beszel-agent.sops.env;
        key = "";
        restartUnits = ["beszel-agent.service"];
      };
    })
  ];
}
