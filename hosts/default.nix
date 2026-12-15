{
  config,
  lib,
  ...
}: let
  hosts = {
    articuno = {
      gui = true;
      ssh = true;
      backup.targets = ["moltres"];
    };
    articuno-wsl.wsl = true;
    mew = {
      gui = true;
      backup.targets = ["moltres"];
    };
    moltres = {
      backup.receive = "/srv/backup";
      publicDomains = [
        "immich.kanto.casa"
        "pocket-id.kanto.casa"
        "seerr.kanto.casa"
      ];
    };
    sandshrew = {};
    slowpoke = {};
  };
in {
  # every ssh host's pinned key (keys/<host>.pub) must be the key its sops
  # secrets are encrypted to, so the two can't drift after a reinstall
  perSystem = {pkgs, ...}: {
    checks.host-keys = let
      sshHosts = lib.attrNames (lib.filterAttrs (_: nixos: nixos.config.host.ssh) config.flake.nixosConfigurations);
    in
      pkgs.runCommand "host-keys" {} ''
        check() {
          want=$(sed -n "s/^ *- &$1 \(ssh-ed25519 [^ ]*\).*/\1/p" ${../.sops.yaml})
          got=$(cut -d' ' -f1,2 "$2")
          if [ "$got" != "$want" ]; then
            echo "keys/$1.pub is '$got', but .sops.yaml has '$want' for $1" >&2
            exit 1
          fi
        }
        ${lib.concatMapStrings (name: "check ${name} ${../keys/${name}.pub}\n") sshHosts}
        touch $out
      '';

    # each file in secrets/ must be encrypted to you and exactly the hosts
    # whose sops.secrets read it. sops keeps the recipients in plain text, so
    # this decrypts nothing.
    checks.secrets-recipients = let
      users = file:
        lib.attrNames (lib.filterAttrs (_: nixos:
          lib.any (s: toString s.sopsFile == toString file)
          (lib.attrValues nixos.config.sops.secrets))
        config.flake.nixosConfigurations);
      files = lib.mapAttrsToList (name: _: ../secrets/${name}) (builtins.readDir ../secrets);
    in
      pkgs.runCommand "secrets-recipients" {} ''
        key() { sed -n "s/^ *- &$1 \([^ ]* *[^ ]*\).*/\1/p" ${../.sops.yaml} | sed 's/ *$//'; }
        check() {
          file=$1 name=$2
          shift 2
          want=$(for r in kirov "$@"; do key "$r"; done | sort)
          got=$(sed -n 's/^ *recipient: //p' "$file" | sort)
          if [ "$got" != "$want" ]; then
            echo "secrets/$name should be encrypted to kirov''${*:+ and $*}; run sops updatekeys after fixing .sops.yaml" >&2
            exit 1
          fi
        }
        ${lib.concatMapStrings (file: "check ${file} ${baseNameOf file} ${toString (users file)}\n") files}
        touch $out
      '';
  };

  flake.nixosConfigurations = lib.mapAttrs (name: _:
    config.flake.lib.nixosSystem {
      modules = [
        ./${name}
        ({config, ...}: {
          networking.hostName = name;
          inherit hosts;
          user.passwordSopsFile = lib.mkDefault ./${name}/password.sops.yaml;
          btrbk.sshKeySopsFile = lib.mkIf (config.host.backup.targets != []) ./${name}/btrbk.sops.yaml;
        })
      ];
    })
  hosts;
}
