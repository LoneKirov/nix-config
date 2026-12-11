# btrbk sends a host's /home and /persistent to its backup targets
# (modules/nixos/btrfs.nix). On the target, the host's key is confined to its
# own directory and can't open forwards, so one host can't reach another's
# backups
{hostPkgs, ...}: let
  sshKeys = import "${hostPkgs.path}/nixos/tests/ssh-keys.nix" hostPkgs;
  inventory = {
    sender.backup = {
      targets = ["receiver"];
      publicKey = sshKeys.snakeOilPublicKey;
    };
    receiver.backup.receive = "/srv/backup";
  };
  # the sender's /home and the receiver's backups, both on btrfs as on the hosts
  btrfsDisk = mountpoint: {
    virtualisation = {
      emptyDiskImages = [1024];
      fileSystems.${mountpoint} = {
        device = "/dev/vdb";
        fsType = "btrfs";
        autoFormat = true;
        # activation, in the initrd, creates the user's home
        neededForBoot = true;
      };
    };
  };
in {
  name = "btrbk";

  nodes = {
    sender = {
      imports = [./host.nix (btrfsDisk "/home")];
      vmTest = {
        hosts = inventory;
        secrets.btrbk_ssh_key = sshKeys.snakeOilPrivateKey;
      };
    };
    receiver = {
      imports = [./host.nix (btrfsDisk "/srv/backup")];
      vmTest.hosts = inventory;
    };
  };

  testScript = ''
    start_all()
    sender.wait_for_unit("multi-user.target")
    receiver.wait_for_unit("sshd.service")
    # disko creates the snapshot directories, and the backup directories are
    # made by hand
    sender.succeed("mkdir /home/.snapshots /persistent/.snapshots", "echo backed-up > /home/marker")
    receiver.succeed("mkdir -p /srv/backup/sender/home /srv/backup/sender/persistent")

    with subtest("btrbk sends /home and /persistent to the target"):
        sender.succeed("systemctl start btrbk-btrbk.service")
        receiver.succeed(
            "grep -qx backed-up /srv/backup/sender/home/home.*/marker",
            "test -d /srv/backup/sender/persistent/persistent.*/etc/ssh",
        )

    # the commands btrbk itself sends, through the sender's key
    ssh = "ssh -o BatchMode=yes -i /run/secrets/btrbk_ssh_key btrbk@receiver"

    with subtest("the sender's key reaches only its own directory"):
        receiver.succeed(
            "btrfs subvolume create /srv/backup/sender/scratch",
            "mkdir /srv/backup/other",
            "btrfs subvolume create /srv/backup/other/home",
        )
        sender.succeed(f"{ssh} -n \"sudo -n btrfs subvolume delete '/srv/backup/sender/scratch'\"")
        receiver.fail("test -e /srv/backup/sender/scratch")
        sender.fail(f"{ssh} -n \"sudo -n btrfs subvolume delete '/srv/backup/other/home'\"")
        receiver.succeed("test -e /srv/backup/other/home")

    with subtest("the sender's key can't open forwards"):
        status, out = sender.execute(f"{ssh} -W localhost:22 </dev/null 2>&1")
        assert status != 0 and "prohibited" in out, out
  '';
}
