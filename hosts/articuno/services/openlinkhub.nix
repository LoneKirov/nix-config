{
  config,
  lib,
  pkgs,
  ...
}: let
  package = pkgs.openlinkhub;
  assets = "${package}/opt/OpenLinkHub";
in {
  # nixpkgs packages OpenLinkHub but has no module to run it yet; this can go
  # once one lands: https://github.com/NixOS/nixpkgs/issues/424725
  users.users.openlinkhub = {
    isSystemUser = true;
    group = "openlinkhub";
  };
  users.groups.openlinkhub = {};

  # gives the openlinkhub user its devices, and /dev/uinput for the virtual
  # keyboard and mouse it creates
  services.udev.packages = [package];

  systemd.services.openlinkhub = {
    inherit (package.meta) description;
    wantedBy = ["multi-user.target"];
    # GPU readings for the dashboard and LCD
    path = [config.hardware.nvidia.package.bin pkgs.pciutils];
    # OpenLinkHub finds its assets and keeps its state relative to its working
    # directory. As upstream's upgrade script does, refresh the database files
    # the package ships only when its version changes. Files OpenLinkHub
    # creates for settings made in the web UI are left alone.
    preStart = ''
      # devices present at boot may not have their udev ownership yet
      udevadm settle --timeout=30
      ln -sfnT ${assets}/static static
      ln -sfnT ${assets}/web web
      if [ "$(cat .package-version 2>/dev/null)" != ${package.version} ]; then
        cp -r --no-preserve=mode,ownership ${assets}/database .
        echo ${package.version} > .package-version
      fi
    '';
    serviceConfig = {
      ExecStart = lib.getExe package;
      User = "openlinkhub";
      Group = "openlinkhub";
      StateDirectory = "openlinkhub";
      WorkingDirectory = "/var/lib/openlinkhub";
      Restart = "always";
      RestartSec = 5;
    };
  };

  persist.directories = ["/var/lib/openlinkhub"];
}
