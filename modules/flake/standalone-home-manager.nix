# The work laptop's flake builds its home-manager configuration through
# lib.homeManagerConfiguration, where modules get no osConfig, so build it here
# with each set of host flags a standalone configuration can choose
{
  config,
  lib,
  ...
}: {
  perSystem = {pkgs, ...}: {
    checks = lib.mapAttrs' (name: flags:
      lib.nameValuePair "standalone-home-manager-${name}"
      (config.flake.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          {
            home = {
              stateVersion = "26.11";
              # the work laptop's user isn't kirov
              username = "standalone";
            };
            host = flags;
          }
        ];
      }).activationPackage) {
      headless = {};
      wsl.wsl = true;
      gui.gui = true;
    };
  };
}
