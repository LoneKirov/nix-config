{
  config,
  inputs,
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
          device = "/dev/disk/by-id/nvme-eui.0025384751a24e91";
          content = {
            type = "gpt";
            partitions = {
              ESP = {
                priority = 1;
                name = "ESP";
                start = "1M";
                end = "1024M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                  mountOptions = ["umask=0077"];
                };
              };
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptroot";
                  settings = {
                    allowDiscards = true;
                    crypttabExtraOpts = [
                      # measure the volume key into PCR 15 once unlocked. The TPM keyslot is
                      # also enrolled to need PCR 15 all zeroes, so once a swapped-in volume
                      # has been unlocked here, the TPM won't unseal the real one's key
                      "tpm2-device=auto"
                      "tpm2-measure-pcr=yes"
                    ];
                  };
                  content = {
                    type = "btrfs";
                    extraArgs = ["-f"];
                    mountpoint = "/srv/root";
                    subvolumes = {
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
                      "/persistent/.snapshots" = {};
                      "/home" = {
                        mountOptions = ["compress=zstd"];
                        mountpoint = "/home";
                      };
                      "/home/.snapshots" = {};
                      "/swap" = {
                        mountpoint = "/.swap";
                        swap = {
                          swapfile.size = "64G";
                        };
                      };
                    };
                  };
                };
              };
            };
          };
        };
      };
      nodev = {
        # /tmp is a separate tmpfs, so this only holds /etc and state that isn't persisted
        "/" = {
          fsType = "tmpfs";
          mountOptions = ["defaults" "size=25%" "mode=755"];
        };
      };
    };
    fileSystems."/mnt/games" = {
      device = "/dev/disk/by-id/nvme-eui.0025384751a24e91-part3";
      fsType = "ntfs3";
      options = [
        "uid=${toString config.users.users.${config.user.username}.uid}"
        "gid=${toString config.users.groups.users.gid}"
        "nofail"
      ];
    };
  };
}
