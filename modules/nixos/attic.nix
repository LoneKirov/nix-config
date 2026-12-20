{
  config,
  lib,
  ...
}: {
  # push and pull access to the kanto cache, for attic-client in home-manager
  config = lib.mkIf (config.user.flakeCheckout != null) {
    sops.secrets.attic-token = {
      format = "yaml";
      sopsFile = ../../secrets/attic-token.sops.yaml;
      key = "token";
      owner = config.user.username;
    };
  };
}
