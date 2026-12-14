_: {
  imports = [
    ./crowdsec.nix
    ./disk-config.nix
    ./network.nix
    ./passthrough.nix
    ./tailscale.nix
  ];

  boot = {
    # no TPM
    lanzaboote.enable = false;
    # the VPS boots legacy BIOS; disko points GRUB at the disk
    loader = {
      systemd-boot.enable = false;
      grub = {
        enable = true;
        configurationLimit = 5;
      };
    };
  };
  zramSwap.enable = true;
  services.smartd.enable = false;
  # nothing here is worth restoring; a broken host gets reinstalled
  btrbk.enable = false;
  # sudo uses the forwarded ssh agent (modules/nixos/pam.nix)
  user.passwordSopsFile = null;

  # evaluating the flake needs more memory than this host has
  upgrade.fromCI = true;

  system.stateVersion = "26.11";
  hardware.facter.reportPath = ./facter.json;
}
