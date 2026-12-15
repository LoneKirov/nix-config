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
    systemd.services.crowdsec.restartTriggers = map builtins.toJSON [
      cfg.hub
      (cfg.settings.config.prometheus or null)
    ];
  };
}
