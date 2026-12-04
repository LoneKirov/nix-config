{
  config,
  inputs,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
  ];

  config.disko.devices = {
    disk = {
      main = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-eui.e8238fa6bf530001001b448b4df1708f";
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
                  mountpoint = "/srv/root";
                  extraArgs = ["-f"];
                  subvolumes = {
                    "/home" = {
                      mountOptions = ["compress=zstd"];
                      mountpoint = "/home";
                    };
                    "/home/.snapshots" = {};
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
}
