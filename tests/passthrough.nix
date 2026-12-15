# sandshrew forwards TLS for moltres's public names, unopened, to moltres's
# edge port with a PROXY protocol header (hosts/sandshrew/services/passthrough.nix).
# moltres is a stand-in that answers with the client address from the header
# and the name the client asked for, since its Caddy image can't be built
# offline.
{hostPkgs, ...}: let
  public = "public.example";
  tls = hostPkgs.runCommand "edge-tls" {nativeBuildInputs = [hostPkgs.openssl];} ''
    mkdir $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 36500 \
      -subj /CN=${public} -addext subjectAltName=DNS:${public},DNS:lan.example \
      -keyout $out/key.pem -out $out/cert.pem
  '';
  connLimit = hostPkgs.writeText "conn-limit.py" ''
    import select
    import socket
    import sys

    host = sys.argv[1]
    # connections count against the limit before the TLS hello arrives, and
    # sandshrew waits 5 s for one, so these stay open long enough
    held = [socket.create_connection((host, 443)) for _ in range(64)]
    extra = socket.create_connection((host, 443))
    extra.settimeout(3)
    try:
        assert extra.recv(1) == b"", "a 65th connection got data"
    except ConnectionResetError:
        pass
    closed, _, _ = select.select(held, [], [], 0.5)
    assert not closed, f"{len(closed)} connections within the limit closed"
  '';
in {
  name = "passthrough";

  nodes = {
    sandshrew = {nodes, ...}: {
      imports = [
        ./host.nix
        ../hosts/sandshrew/services/passthrough.nix
      ];
      vmTest = {
        hosts = {
          sandshrew = {};
          moltres.publicDomains = [public];
        };
        # an address, since the name would go to Tailscale's resolver
        secrets.moltres-tailnet-name = nodes.moltres.networking.primaryIPAddress;
      };
    };

    moltres = {
      services.nginx = {
        enable = true;
        virtualHosts.edge = {
          listen = [
            {
              addr = "0.0.0.0";
              port = 8443;
              ssl = true;
              proxyProtocol = true;
            }
          ];
          onlySSL = true;
          sslCertificate = "${tls}/cert.pem";
          sslCertificateKey = "${tls}/key.pem";
          locations."/".return = ''200 "$proxy_protocol_addr $ssl_server_name\n"'';
        };
      };
      networking.firewall.allowedTCPPorts = [8443];
    };

    client = {pkgs, ...}: {
      environment.systemPackages = [pkgs.python3];
    };
  };

  testScript = {nodes, ...}: let
    sandshrew = nodes.sandshrew.networking.primaryIPAddress;
    client = nodes.client.networking.primaryIPAddress;
    curl = name: port: "curl -sS --max-time 10 --resolve ${name}:${toString port}:${sandshrew}";
  in ''
    start_all()
    moltres.wait_for_open_port(8443)
    sandshrew.wait_for_open_port(443)
    client.wait_for_unit("multi-user.target")

    with subtest("a public name reaches moltres with the client's address"):
        reply = client.succeed("${curl public 443} -k https://${public}/")
        assert reply.split() == ["${client}", "${public}"], reply

    with subtest("other names and connections without one are refused"):
        client.fail("${curl "lan.example" 443} -k https://lan.example/")
        client.fail("curl -sS --max-time 10 -k https://${sandshrew}/")

    with subtest("plain http redirects public names and drops the rest"):
        location = client.succeed(
            "${curl public 80} -o /dev/null -w '%{http_code} %{redirect_url}' http://${public}/a?b"
        )
        assert location == "301 https://${public}/a?b", location
        client.fail("${curl "lan.example" 80} http://lan.example/")

    with subtest("a client gets at most 64 connections at once"):
        client.succeed("python3 ${connLimit} ${sandshrew}")
  '';
}
