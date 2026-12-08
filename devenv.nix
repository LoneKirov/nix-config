{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: {
  packages = let
    system = pkgs.stdenv.hostPlatform.system;
    # evaluated from the working tree rather than the kirov input's store
    # copy, so devenv watches modules/nixvim and reloads the shell on edits
    nvim =
      (inputs.kirov.lib.evalNixvim {
        inherit system;
        baseModule = ./modules/nixvim;
      }).config.build.package;
  in
    with pkgs; [
      age
      alejandra
      claude-code
      nvim
      nix-output-monitor
      nurl
      sops
    ];

  # the kirov age key is the Bitwarden secure note "kirov age key", so sops
  # reads it through rbw and it never sits unencrypted on disk
  env.SOPS_AGE_KEY_CMD = pkgs.writeShellScript "sops-age-key" ''
    # rbw hands pinentry the tty on its stdin, but sops runs key commands with
    # stdin on /dev/null, so pass on the terminal sops is running in
    tty=$(${lib.getExe' pkgs.procps "ps"} -o tty= -p $$)
    case $tty in pts/* | tty*) export RBW_TTY=/dev/$tty ;; esac
    exec rbw get 'kirov age key'
  '';

  languages.nix.enable = true;

  claude.code.enable = true;

  # devenv test starts every process, and CI and local test runs shouldn't
  # push to the cache
  processes = lib.mkIf (!config.devenv.isTesting) {
    attic-watch-store.exec = "${lib.getExe pkgs.attic-client} watch-store kanto";
  };

  # kirov isn't a trusted user on the hosts, so they reject unsigned paths
  # copied from here. kanto signs what it serves, so after this a host can
  # substitute the system: nh os switch --target-host <host> --use-substitutes
  scripts.kanto-push = {
    description = "Build hosts' systems and push them to the kanto cache";
    exec = ''
      set -euo pipefail
      if [ $# -eq 0 ]; then
        echo "usage: kanto-push <host>..." >&2
        exit 1
      fi
      installables=()
      for host in "$@"; do
        installables+=("$DEVENV_ROOT#nixosConfigurations.$host.config.system.build.toplevel")
      done
      outs=$(nix build --no-link --print-out-paths "''${installables[@]}")
      # shellcheck disable=SC2086
      ${lib.getExe pkgs.attic-client} push kanto $outs
    '';
  };

  tasks = {
    "test:all-systems".exec = "nix flake check --build-all --all-systems";
  };

  enterTest = ''
    nix flake check --build-all
  '';
}
