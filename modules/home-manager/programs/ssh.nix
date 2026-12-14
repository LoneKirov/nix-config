{
  lib,
  osConfig,
  ...
}: {
  programs.ssh = {
    enable = lib.mkDefault true;
    enableDefaultConfig = false;
    settings = let
      sshHosts = lib.filterAttrs (_: host: host.ssh) (osConfig.hosts or {});
      settings =
        lib.mapAttrsToList (name: host: let
          # headless hosts authenticate sudo against the forwarded agent (see
          # modules/nixos/pam.nix); gui hosts run their own rbw agent
          block = lib.optionalAttrs (! host.gui) {forwardAgent = true;};
        in {
          "${name}" = block;
          "${name}.lan" = block;
        })
        sshHosts;
    in
      lib.mkMerge settings;
  };
}
