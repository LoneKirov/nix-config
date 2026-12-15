# the passthrough never sees HTTP, so this is mostly for the community blocklist
{config, ...}: {
  services = {
    crowdsec = {
      enable = true;
      autoUpdateService = true;
      # sshd, plus the syslog parser its journal lines go through first
      hub.collections = ["crowdsecurity/linux"];
      # crowdsec-setup can only write under data_dir
      settings.config.api.server.online_client.credentials_path = "${config.services.crowdsec.settings.config.config_paths.data_dir}/online_api_credentials.yaml";
    };
    crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = true;
    };
  };
  persist.directories = [
    "/var/lib/crowdsec"
    "/var/lib/crowdsec-firewall-bouncer-register"
  ];
}
