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
          device = "/dev/disk/by-id/nvme-eui.0025385a0144af49";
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
        storage1 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500eb83185c";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptstorage1";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        storage2 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500ebada367";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptstorage2";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        storage3 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500b2dafc1b";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptstorage3";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        storage4 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500b2f77a9f";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptstorage4";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                  content = {
                    type = "btrfs";
                    extraArgs = [
                      "-f"
                      "-d raid1"
                      "-m raid1c3"
                      "--label storage"
                      "/dev/mapper/cryptstorage1"
                      "/dev/mapper/cryptstorage2"
                      "/dev/mapper/cryptstorage3"
                    ];
                    mountpoint = "/srv/storage";
                    subvolumes = {
                      "/arr" = {
                        mountOptions = ["compress=zstd"];
                        mountpoint = "/srv/arr";
                      };
                      "/arr/.snapshots" = {};
                      "/arr/data" = {};
                      "/immich" = {
                        mountOptions = ["compress=zstd"];
                        mountpoint = "/srv/immich";
                      };
                      "/immich/.snapshots" = {};
                      "/syncthing" = {
                        mountOptions = ["compress=zstd"];
                        mountpoint = "/srv/syncthing";
                      };
                      "/syncthing/.snapshots" = {};
                    };
                  };
                };
              };
            };
          };
        };
        backup1 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500a5a27769";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptbackup1";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        backup2 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500afd9dfed";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptbackup2";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        backup3 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500b228e878";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptbackup3";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                };
              };
            };
          };
        };
        backup4 = {
          type = "disk";
          device = "/dev/disk/by-id/wwn-0x5000c500b1ec91aa";
          content = {
            type = "gpt";
            partitions = {
              luks = {
                size = "100%";
                content = {
                  type = "luks";
                  name = "cryptbackup4";
                  initrdUnlock = false;
                  settings = {
                    allowDiscards = true;
                  };
                  content = {
                    type = "btrfs";
                    extraArgs = [
                      "-f"
                      "-d raid1"
                      "-m raid1c3"
                      "--label backup"
                      "/dev/mapper/cryptbackup1"
                      "/dev/mapper/cryptbackup2"
                      "/dev/mapper/cryptbackup3"
                    ];
                    mountpoint = "/srv/backup";
                    mountOptions = ["compress=zstd"];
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
    environment.etc.crypttab.text = let
      disks = config.disko.devices.disk;
      mkCrypttabEntry = disk: let
        luks = disk.content.partitions.luks.content;
      in "${luks.name} ${disk.device}-part1 none tpm2-device=auto";
    in ''
      ${mkCrypttabEntry disks.storage1}
      ${mkCrypttabEntry disks.storage2}
      ${mkCrypttabEntry disks.storage3}
      ${mkCrypttabEntry disks.storage4}
      ${mkCrypttabEntry disks.backup1}
      ${mkCrypttabEntry disks.backup2}
      ${mkCrypttabEntry disks.backup3}
      ${mkCrypttabEntry disks.backup4}
    '';
  };
}
