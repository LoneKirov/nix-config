{
  inputs,
  lib,
  ...
}: {
  perSystem = {
    pkgs,
    system,
    ...
  }: {
    # CI's aarch64 runner has no KVM
    checks = lib.optionalAttrs (system == "x86_64-linux") (lib.mapAttrs' (name: test:
      lib.nameValuePair "vm-${name}" (pkgs.testers.runNixOSTest {
        imports = [test];
        # rather than the default hour
        globalTimeout = 15 * 60;
        node = {
          specialArgs = {inherit inputs;};
          # nodes set nixpkgs.config like the hosts
          pkgsReadOnly = false;
        };
      })) {
      boot = ./boot.nix;
      btrbk = ./btrbk.nix;
      ci-upgrade = ./ci-upgrade.nix;
      passthrough = ./passthrough.nix;
      remote-sudo = ./remote-sudo.nix;
    });
  };
}
