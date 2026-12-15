{
  config,
  lib,
  ...
}: let
  cfg = config.services.crowdsec;
in {
  # The module only reloads crowdsec, with SIGHUP, when its config files
  # change, and some changes need a restart:
  # - crowdsec-setup installs hub items, which crowdsec loads only when it
  #   starts. Restarting pulls in crowdsec-setup, which it is ordered after.
  # - a reload restarts the LAPI server but not the Prometheus listener.
  config = lib.mkIf cfg.enable {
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
    systemd.services.crowdsec.restartTriggers = map builtins.toJSON [
      cfg.hub
      (cfg.settings.config.prometheus or null)
    ];
  };
}
