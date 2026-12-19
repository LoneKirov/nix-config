{
  config,
  lib,
  ...
}: let
  public = config.hosts.moltres.publicDomains;
in {
  sops = {
    secrets.moltres-tailnet-name = {
      format = "yaml";
      sopsFile = ./passthrough.sops.yaml;
      key = "moltres_name";
    };
    templates.nginx-moltres-upstream = {
      # the port moltres's Caddy serves its publicDomains on
      content = "server ${config.sops.placeholder.moltres-tailnet-name}:8443 resolve;\n";
      owner = config.services.nginx.user;
      restartUnits = ["nginx.service"];
    };
  };

  services.nginx = {
    enable = true;
    # each forwarded connection holds two, and systemd's soft limit of 1024
    # file descriptors would cap nginx below that
    eventsConfig = "worker_connections 8192;";
    appendConfig = "worker_rlimit_nofile 16384;";
    streamConfig = ''
      limit_conn_zone $binary_remote_addr zone=perclient:1m;
      # `resolve` lets nginx start before tailscaled is up
      resolver 100.100.100.100 valid=60s;
      upstream moltres {
        zone moltres 64k;
        include ${config.sops.templates.nginx-moltres-upstream.path};
      }
      map $ssl_preread_server_name $upstream {
        ${lib.concatMapStrings (name: "${name} moltres;\n") public}
        # refuse any other name
        default 127.0.0.1:9;
      }
      server {
        listen 443;
        listen [::]:443;
        ssl_preread on;
        # a client sends its TLS hello right away
        preread_timeout 5s;
        limit_conn perclient 64;
        proxy_pass $upstream;
        proxy_protocol on;
      }
    '';
    virtualHosts =
      lib.genAttrs public (_: {
        locations."/".return = "301 https://$host$request_uri";
      })
      // {
        "_" = {
          default = true;
          locations."/".return = "444";
        };
      };
  };
  networking.firewall.allowedTCPPorts = [80 443];
}
