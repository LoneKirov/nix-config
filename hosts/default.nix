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
        "adammill.dev"
        "immich.kanto.casa"
        "pocket-id.kanto.casa"
        "seerr.kanto.casa"
      ];
    };
    sandshrew = {};
    slowpoke = {};
  };
in {
  perSystem = {pkgs, ...}: {
    # each sops file in secrets/ and modules/ must be encrypted to you and
    # exactly the hosts whose sops.secrets read it. sops keeps the recipients in
    # plain text, so this decrypts nothing.
    checks.secrets-recipients = let
      users = file:
        lib.attrNames (lib.filterAttrs (_: nixos:
            lib.any (s: toString s.sopsFile == toString file)
            (lib.attrValues nixos.config.sops.secrets))
          config.flake.nixosConfigurations);
      files =
        lib.filter (file: builtins.match ".*\\.sops\\..*" (baseNameOf file) != null)
        (lib.filesystem.listFilesRecursive ../secrets ++ lib.filesystem.listFilesRecursive ../modules);
      relative = file: lib.removePrefix "${toString ../.}/" (toString file);
    in
      pkgs.runCommand "secrets-recipients" {} ''
        key() { sed -n "s/^ *- &$1 \([^ ]*\).*/\1/p" ${../.sops.yaml}; }
        failed=
        check() {
          file=$1 name=$2
          shift 2
          want=$(for r in kirov "$@"; do key "$r"; done | sort)
          # yaml files list recipients as `recipient:`, dotenv files as
          # sops_age__list_N__map_recipient=
          got=$(sed -n -e 's/^ *recipient: //p' -e 's/^sops_age__list_[0-9]*__map_recipient=//p' "$file" | sort)
          if [ "$got" != "$want" ]; then
            echo "$name should be encrypted to kirov''${*:+ and $*}" >&2
            failed=1
          fi
        }
        ${lib.concatMapStrings (file: "check ${file} ${relative file} ${toString (users file)}\n") files}
        if [ -n "$failed" ]; then
          echo "run sops updatekeys on these after fixing .sops.yaml" >&2
          exit 1
        fi
        touch $out
      '';
  };

  flake.nixosConfigurations =
    lib.mapAttrs (name: _:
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
