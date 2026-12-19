# Makes a test node a headless host built from modules/nixos, named after the
# node. Its sops secrets are placeholders encrypted at build time to a test age
# identity, which goes on /persistent with a fixed ssh host key before the first
# boot, as when a host is installed
{
  config,
  lib,
  pkgs,
  ...
}: let
  sshKeys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  sshHostKey =
    (lib.findFirst (key: key.type == "ed25519")
      (throw "the test host key needs an ed25519 key in services.openssh.hostKeys")
      config.services.openssh.hostKeys).path;
  ageKey = pkgs.runCommand "vm-test-age-key" {nativeBuildInputs = [pkgs.age];} ''
    mkdir $out
    age-keygen -o $out/key.txt
    age-keygen -y $out/key.txt > $out/recipient
  '';

  encrypt = name: secret: let
    value =
      config.vmTest.secrets.${
        name
      }
      or (
        if secret.format == "dotenv" && secret.key == ""
        then "VM_TEST=1\n"
        else "vm-test"
      );
    valueFile =
      if builtins.isString value
      then pkgs.writeText "vm-test-secret-${name}-value" value
      else value;
    key = lib.escapeShellArg secret.key;
    # yaml and json secrets are a key in the file; dotenv and binary ones with
    # an empty key are the whole file
    plaintext =
      if lib.elem secret.format ["yaml" "json"]
      then "jq -n --arg key ${key} --rawfile value ${valueFile} '{($key): $value}'"
      else if secret.key != ""
      then "printf '%s=%s\\n' ${key} \"$(< ${valueFile})\""
      else "cat ${valueFile}";
  in
    pkgs.runCommand "vm-test-secret-${name}" {nativeBuildInputs = [pkgs.jq pkgs.sops];} ''
      ${plaintext} > plaintext
      sops encrypt --age "$(< ${ageKey}/recipient)" \
        --input-type ${secret.format} --output-type ${secret.format} plaintext > $out
    '';
in {
  imports = [../modules/nixos];

  options = {
    vmTest = {
      hosts = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = {${config.networking.hostName} = {};};
        description = "The host inventory, which must include this node.";
      };
      secrets = lib.mkOption {
        type = lib.types.attrsOf (lib.types.either lib.types.str lib.types.path);
        default = {};
        description = "Plaintext for sops secrets by name, as a string or a file: the value of a yaml, json or keyed dotenv secret, or the whole file otherwise. Others get a placeholder.";
      };
    };
    # merges into sops-nix's option, swapping each secret's file for one built here
    sops.secrets = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({
        name,
        config,
        ...
      }: {
        config.sopsFile = lib.mkForce (encrypt name config);
      }));
    };
  };

  config = {
    hosts = config.vmTest.hosts;
    nixpkgs.config.allowUnfree = true;
    system = {
      stateVersion = "26.11";
      # test nodes leave out switch-to-configuration otherwise
      switch.enable = true;
    };

    # every secret's file is replaced above
    user.passwordSopsFile = lib.mkDefault pkgs.emptyFile;
    btrbk.sshKeySopsFile = pkgs.emptyFile;
    # the password is `test`
    vmTest.secrets.user_hashed_password = lib.mkDefault "$6$vmtestsaltvmtest$Vwi9J4hMlRZXQ2LumMZnTU3K.ZrjEf5xvG.SmQh4DM87fcbc5FL4V1aGt9SjhIdVFQKnG7NMzq8kHa9QvEZGp1";
    # validation hashes each sops file during evaluation, which for files
    # built here would mean import from derivation
    sops.validateSopsFiles = false;

    # every test node has the same host key, rather than one in keys/
    programs.ssh.knownHosts = lib.mapAttrs (_: _: {
      publicKeyFile = lib.mkForce null;
      publicKey = sshKeys.snakeOilEd25519PublicKey;
    }) (lib.filterAttrs (_: host: host.ssh) config.hosts);
    # the VM boots its kernel directly
    boot = {
      lanzaboote.enable = false;
      loader.systemd-boot.enable = false;
      loader.grub.enable = false;
    };
    # virtio disks have no SMART
    services.smartd.enable = false;
    # the agent won't start without a hub's key
    services.beszel.agent.enable = false;
    # without a network, curl retries an unresolved name for half a minute but
    # gives up on a refused connection at once
    networking.hosts."127.0.0.1" = ["hc-ping.com"];
    systemd = {
      # determinate-nixd takes about 20 s to stop in these VMs
      services.nix-daemon.serviceConfig.TimeoutStopSec = 3;
      # tests run btrbk themselves; an hourly run would fail on the tmpfs /home
      timers = lib.mkIf config.btrbk.enable {btrbk-btrbk.wantedBy = lib.mkForce [];};
    };

    boot.initrd.systemd = {
      contents = {
        "/etc/vm-test/ssh_host_ed25519_key".source = sshKeys.snakeOilEd25519PrivateKey;
        "/etc/vm-test/ssh_host_ed25519_key.pub".text = sshKeys.snakeOilEd25519PublicKey;
        "/etc/vm-test/age-key.txt".source = "${ageKey}/key.txt";
      };
      # sops decrypts the user's password during activation in the initrd
      services.vm-test-host-key = {
        description = "Install the test host keys";
        requiredBy = ["initrd-nixos-activation.service"];
        before = ["initrd-nixos-activation.service"];
        unitConfig = {
          DefaultDependencies = false;
          RequiresMountsFor = "/sysroot${config.persist.mountpoint}";
        };
        serviceConfig.Type = "oneshot";
        script = ''
          key=/sysroot${sshHostKey}
          if [ ! -e "$key" ]; then
            mkdir -p "$(dirname "$key")"
            install -m 600 /etc/vm-test/ssh_host_ed25519_key "$key"
            install -m 644 /etc/vm-test/ssh_host_ed25519_key.pub "$key.pub"
          fi
          key=/sysroot${config.sops.age.keyFile}
          if [ ! -e "$key" ]; then
            install -D -m 600 /etc/vm-test/age-key.txt "$key"
          fi
        '';
      };
    };

    virtualisation = {
      memorySize = 2048;
      # a tmpfs root as on the hosts, so only /persistent survives a reboot
      diskImage = null;
      emptyDiskImages = [1024];
      fileSystems.${config.persist.mountpoint} = {
        device = "/dev/vda";
        fsType = "btrfs";
        autoFormat = true;
        neededForBoot = true;
      };
    };
  };
}
