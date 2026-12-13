{config, ...}: {
  # the VPS has a static address and no DHCP
  networking = {
    networkmanager.enable = false;
    useNetworkd = true;
    useDHCP = false;
  };
  hardware.facter.detected.dhcp.enable = false;
  services.resolved.enable = true;

  sops = {
    secrets = {
      uplink-address = {
        format = "yaml";
        sopsFile = ./network.sops.yaml;
        key = "address";
      };
      uplink-gateway = {
        format = "yaml";
        sopsFile = ./network.sops.yaml;
        key = "gateway";
      };
    };
    templates.uplink-network = {
      path = "/etc/systemd/network/10-uplink.network";
      content = ''
        [Match]
        Type=ether

        [Network]
        Address=${config.sops.placeholder.uplink-address}
        Gateway=${config.sops.placeholder.uplink-gateway}
        DNS=1.1.1.1 9.9.9.9
      '';
      mode = "0444";
      restartUnits = ["systemd-networkd.service"];
    };
  };
}
