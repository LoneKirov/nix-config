{
  imports = [
    ./btrfs.nix
    ./disk-config.nix
    ./framework-amd-ai-300-series
    ./services
  ];

  boot = {
    binfmt.emulatedSystems = ["aarch64-linux"];
    # The Corsair K100 stays powered through the monitor's KVM hub while the
    # host sleeps, and on a plain resume it floods "input irq status -75" and
    # stops typing. RESET_RESUME (b) makes the kernel reset it on every resume.
    kernelParams = ["usbcore.quirks=1b1c:1bc5:b"];
  };
  system.stateVersion = "26.11";
  hardware = {
    facter.reportPath = ./facter.json;
    ledger.enable = true;
  };
  user.hm = {
    programs = {
      faugus-flatpak.enable = true;
      spotify-flatpak.enable = true;
      steam-flatpak.enable = true;
    };
    services.rbw-agent.enable = true;
  };
}
