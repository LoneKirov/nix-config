{
  config,
  lib,
  ...
}: {
  sops.secrets.tailscale-auth-key = {
    format = "yaml";
    sopsFile = ./tailscale.sops.yaml;
    key = "auth_key";
  };

  # tailnet access is governed by Tailscale ACLs
  networking.firewall.trustedInterfaces = ["tailscale0"];

  # the ACLs let sandshrew reach moltres only on Caddy's edge port
  # (hosts/moltres/services/caddy)
  nix.settings.substituters = lib.mkForce [
    "https://cache.kanto.casa:8443"
    "https://cache.nixos.org/"
  ];

  services = {
    tailscale = {
      authKeyFile = config.sops.secrets.tailscale-auth-key.path;
      openFirewall = true;
    };
    beszel.agent.environment.HUB_URL = "https://beszel.kanto.casa:8443";
    # ssh only over the tailnet
    openssh.openFirewall = false;
  };
}
