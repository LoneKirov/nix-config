{
  config,
  lib,
  pkgs,
  ...
}: {
  options.services.caddy-podman = {
    virtualHosts = lib.mkOption {
      type = lib.types.attrsOf lib.types.lines;
      default = {};
      description = "Accumulator for containerized Caddy virtual hosts.";
    };
    wildcardDomains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["*.example.com"];
      description = ''
        Accumulator for wildcard domains, such as `*.example.com`, to get one
        certificate for. Virtual hosts under one use its certificate rather
        than getting their own, which keeps their names out of Certificate
        Transparency logs. Requests for its subdomains that match no virtual
        host are aborted.
      '';
    };
    edgeDomains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = ''
        Virtual hosts that sandshrew's own services and CI use, such as the
        Nix cache. Like `host.publicDomains`, they are also served on the
        edge port, the only port on moltres that the tailnet ACL lets
        sandshrew and CI reach.
      '';
    };
  };
  config = let
    cfg = config.services.caddy-podman;
    # serves `host.publicDomains` to sandshrew, which forwards public
    # connections here with a PROXY protocol header
    edgePort = 8443;
    onEdgePort = config.host.publicDomains ++ cfg.edgeDomains;
    containerAddHosts = lib.mapAttrsToList (domain: _: "${domain}:127.0.0.1") cfg.virtualHosts;
    trustLogins = lib.concatStringsSep "\n" (
      lib.mapAttrsToList (domain: _: ''
        trust login redirect uri domain exact ${domain} path prefix /
      '')
      cfg.virtualHosts
    );
    wildcards = lib.concatMapStringsSep "\n" (domain: ''
      ${domain}, ${domain}:${toString edgePort} {
        abort
      }
    '') (lib.unique cfg.wildcardDomains);
    # CrowdSec reads these from the journal (../crowdsec)
    publicSite = ''
      log {
        output stderr
        format json
      }
      crowdsec
    '';
    mkSite = addresses: directives: extraConfig: ''
      ${addresses} {
        header Strict-Transport-Security "max-age=31536000"
        ${directives}
        ${extraConfig}
      }
    '';
    domains = lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        domain: extraConfig: let
          edgeAddress = "${domain}:${toString edgePort}";
        in
          if lib.elem domain config.host.publicDomains
          then
            # AppSec fails closed, so the LAN's sites leave it out to keep
            # working without it. The edge port needs its own site block: a
            # matcher on the local port would see the one in sandshrew's PROXY
            # header.
            mkSite domain publicSite extraConfig
            + mkSite edgeAddress "${publicSite}\nappsec" extraConfig
          else
            # Caddy lists these in the edge port's skip_hosts with the port
            # attached, which no request matches, so they'd be logged there
            mkSite "${domain}${lib.optionalString (lib.elem domain onEdgePort) ", ${edgeAddress}"}" "log_skip" extraConfig
      )
      cfg.virtualHosts
    );
    caddyfile = pkgs.writeText "Caddyfile" ''
      {
        email caddy@adammill.dev
        order crowdsec first
        order appsec after crowdsec
        order authenticate before respond
        # bans from sandshrew's LAPI, and AppSec from moltres's CrowdSec
        # (../crowdsec). Requests pass while the LAPI is unreachable, but the
        # edge port's get a 500 while AppSec is. moltres's CrowdSec can't
        # start without sandshrew's LAPI, so only sites that are reached
        # through sandshrew can depend on AppSec.
        crowdsec {
          api_url {$CROWDSEC_LAPI_URL}
          api_key {$CROWDSEC_BOUNCER_KEY}
          appsec_url http://host.containers.internal:7422
          # enough for the forms and JSON the rules look at, without
          # buffering whole immich uploads
          appsec_max_body_bytes 1048576
        }
        acme_dns cloudflare {$CLOUDFLARE_API_TOKEN}
        # with shared wildcard certificates, a connection sandshrew forwards
        # could otherwise ask for a LAN-only host in its Host header
        servers {
          strict_sni_host on
        }
        # a port's own servers block replaces the one above
        servers :${toString edgePort} {
          strict_sni_host on
          listener_wrappers {
            proxy_protocol {
              # sandshrew's IPv4 and IPv6 tailnet addresses as /32 and
              # /128 prefixes; it reaches moltres over both. Its own
              # requests carry no header, and from any other source a
              # header is ignored, so no one else can choose the client
              # address apps see.
              allow {$EDGE_PREFIXES}
              fallback_policy ignore
            }
            tls
          }
          # sandshrew forwards only TCP
          protocols h1 h2
        }
        # kanto.casa has split DNS: the LAN answers only A records for it and
        # redirects all port-53 traffic, so the DNS challenge's zone lookup
        # and propagation check would never see the public zone. OpenDNS also
        # answers on port 5353, which the router lets moltres reach.
        tls_resolvers 208.67.222.222:5353 208.67.220.220:5353
        security {
          oauth identity provider generic {
            delay_start 3
            # Discovery goes through this Caddy and only runs at startup. Once the
            # attempts run out, logins fail with "OAuth provider is not ready" until
            # Caddy restarts, so keep trying for an hour.
            retry_attempts 720
            retry_interval 5
            realm generic
            driver generic
            client_id {$POCKET_ID_CLIENT_ID}
            client_secret {$POCKET_ID_SECRET}
            scopes openid email profile
            base_auth_url https://pocket-id.kanto.casa
            metadata_url https://pocket-id.kanto.casa/.well-known/openid-configuration
          }
          authentication portal kanto_portal {
            crypto default token lifetime 86400
            enable identity provider generic
            cookie insecure off
            cookie samesite lax
            cookie domain kanto.casa
            ${trustLogins}
            transform user {
              match realm generic
              action add role user
            }
          }
          authorization policy kanto_policy {
            set auth url /caddy-security/oauth2/generic
            allow roles user
            inject headers with claims
          }
        }
      }

      (reverse_proxy_with_auth) {
        @auth {
          path /caddy-security/*
        }
        route @auth {
          authenticate with kanto_portal
        }
        route /* {
          authorize with kanto_policy
          reverse_proxy {args[0]} {
            {block}
          }
        }
      }

      ${wildcards}

      ${domains}
    '';
    caddyFileFormatted =
      pkgs.runCommandLocal "Caddyfile" {
        nativeBuildInputs = [pkgs.caddy];
      } ''
        caddy fmt - < ${caddyfile} > $out
      '';
  in {
    # Tailscale masquerades traffic it forwards from tailscale0, and podman's
    # port mapping counts as forwarding, so Caddy would see every tailnet peer
    # as the podman bridge, and ignore sandshrew's PROXY headers as coming
    # from an address it doesn't allow
    services.tailscale.extraSetFlags = ["--snat-subnet-routes=false"];
    sops = {
      secrets.caddy = {
        format = "dotenv";
        sopsFile = ./caddy.sops.env;
        key = "";
        restartUnits = ["caddy.service"];
      };
      # the bouncer key is declared in modules/nixos/crowdsec
      templates.caddy-crowdsec = {
        content = ''
          CROWDSEC_LAPI_URL=${config.lib.crowdsec.lapiUrl}
          CROWDSEC_BOUNCER_KEY=${config.sops.placeholder."crowdsec/moltres_caddy_bouncer_key"}
        '';
        restartUnits = ["caddy.service"];
      };
    };
    virtualisation.quadlet = let
      inherit (config.virtualisation.quadlet) builds containers networks volumes;
      inherit (config.lib.quadlet) mkContainer mkNetwork;
    in {
      networks.caddy = mkNetwork "Network for Caddy";
      volumes.caddy = {};
      builds.caddy = {
        unitConfig = {
          Description = "Image build for caddy";
        };
        buildConfig.file = "${./Containerfile}";
      };
      containers.caddy = mkContainer {
        unitConfig = {
          Description = "Caddy services reverse proxy";
          After = [containers.pocket-id.ref];
        };
        containerConfig = {
          image = builds.caddy.ref;
          networks = with networks; [
            caddy.ref
            arr.ref
            esphome.ref
          ];
          publishPorts = ["80:80" "443:443" "${toString edgePort}:${toString edgePort}"];
          addHosts = containerAddHosts;
          environmentFiles = [
            config.sops.secrets.caddy.path
            config.sops.templates.caddy-crowdsec.path
          ];
          environments = {
            HOSTNAME = "%H";
          };
          volumes = [
            "${volumes.caddy.ref}:/data:idmap"
            "${caddyFileFormatted}:/etc/caddy/Caddyfile:ro,idmap"
          ];
        };
      };
    };
    services.caddy-podman = {
      wildcardDomains = [
        "*.kanto.casa"
        "*.moltres.kanto.casa"
      ];
      virtualHosts = {
        "kvm.moltres.kanto.casa" = ''
          reverse_proxy moltres-kvm.lan:443 {
            transport http {
              tls
              tls_insecure_skip_verify
            }
          }
        '';
      };
    };
  };
}
