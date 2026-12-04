{
  config,
  inputs,
  lib,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
  ];

  config = {
    disko.devices = {
      disk = {
        main = {
          type = "disk";
          device = "/dev/mmcblk0";
          content = {
            type = "gpt"; # made a hybrid MBR/GPT by hand after disko runs
            partitions = {
              ESP = {
                priority = 1;
                name = "ESP";
                start = "1M";
                end = "512M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                  mountOptions = ["umask=0077"];
                };
              };
              root = {
                size = "100%";
                content = {
                  type = "btrfs";
                  extraArgs = ["-f"];
                  mountpoint = "/srv/root";
                  subvolumes =
                    {
                      "/home" = {
                        mountOptions = ["compress=zstd"];
                        mountpoint = "/home";
                      };
                      "/nix" = {
                        mountOptions = [
                          "compress=zstd"
                          "noatime"
                        ];
                        mountpoint = "/nix";
                      };
                      "/persistent" = {
                        mountOptions = [
                          "compress=zstd"
                        ];
                        mountpoint = config.persist.mountpoint;
                      };
                    }
                    // lib.optionalAttrs config.btrbk.enable {
                      "/home/.snapshots" = {};
                      "/persistent/.snapshots" = {};
                    };
                };
              };
            };
          };
        };
      };
      nodev = {
        "/" = {
          fsType = "tmpfs";
          mountOptions = ["defaults" "size=25%" "mode=755"];
        };
      };
    };
  };
}
