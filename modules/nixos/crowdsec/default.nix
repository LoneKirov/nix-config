{
  config,
  lib,
  ...
}: let
  cfg = config.services.crowdsec;
in {
  config = lib.mkIf cfg.enable {
    # moltres's LAPI logins and bouncer keys, which sandshrew registers, and
    # sandshrew's tailnet address. Hosts add the restartUnits they need.
    sops.secrets =
      lib.genAttrs (map (key: "crowdsec/${key}") [
        "lapi_address"
        "moltres_password"
        "moltres_caddy_bouncer_key"
        "moltres_firewall_bouncer_key"
        "web_ui_password"
      ]) (name: {
        format = "yaml";
        sopsFile = ../../../secrets/crowdsec.sops.yaml;
        key = lib.removePrefix "crowdsec/" name;
      });

    # sandshrew's LAPI, for sops templates
    lib.crowdsec.lapiUrl = "http://${config.sops.placeholder."crowdsec/lapi_address"}:8080";

    # Every host's firewall bouncer enforces every host's decisions, so a
    # tailnet device banned on one would lose them all. crowdsecurity/whitelists
    # covers only the RFC 1918 ranges.
    services.crowdsec.settings.parsers.s02Enrich = [
      {
        name = "kanto/tailnet-whitelist";
        description = "Whitelist tailnet devices";
        whitelist = {
          reason = "tailnet";
          cidr = ["100.64.0.0/10" "fd7a:115c:a1e0::/48"];
        };
      }
    ];

    # The module only reloads crowdsec, with SIGHUP, when its config files
    # change, and some changes need a restart:
    # - crowdsec-setup installs hub items, which crowdsec loads only when it
    #   starts. Restarting pulls in crowdsec-setup, which it is ordered after.
    # - a reload restarts the LAPI server but not the Prometheus listener.
    systemd.services.crowdsec.restartTriggers = map builtins.toJSON [
      cfg.hub
      (cfg.settings.config.prometheus or null)
    ];
  };
}
