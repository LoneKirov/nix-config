{config, ...}: let
  domain = "beszel.kanto.casa";
in {
  services.beszel.hub = {
    enable = true;
    host = "0.0.0.0";
    environment = {
      APP_URL = "https://${domain}";
      DISABLE_PASSWORD_AUTH = "true";
    };
  };
  persist.directories = [
    "/var/lib/private/beszel-hub" # DynamicUser state
  ];

  services.caddy-podman = {
    edgeDomains = [domain];
    virtualHosts.${domain} = ''
      request_body {
          max_size 10MB
      }
      reverse_proxy host.containers.internal:8090 {
          transport http {
              read_timeout 360s
          }
      }
    '';
  };
  networking.firewall.interfaces.${config.lib.quadlet.bridgeInterfaces}.allowedTCPPorts = [8090];
}
