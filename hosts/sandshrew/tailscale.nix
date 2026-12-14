{config, ...}: {
  sops.secrets.tailscale-auth-key = {
    format = "yaml";
    sopsFile = ./tailscale.sops.yaml;
    key = "auth_key";
  };
  services.tailscale = {
    authKeyFile = config.sops.secrets.tailscale-auth-key.path;
    openFirewall = true;
  };

  # tailnet access is governed by Tailscale ACLs
  networking.firewall.trustedInterfaces = ["tailscale0"];
  # ssh only over the tailnet
  services.openssh.openFirewall = false;
}
