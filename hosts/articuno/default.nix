{
  imports = [
    ./bluetooth.nix
    ./btrfs.nix
    ./disk-config.nix
    ./howdy.nix
    ./lanzaboote.nix
    ./nvidia.nix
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
  # Windows on the other drive keeps the RTC in local time; without this, each
  # OS boots with its clock off by the UTC offset after the other has run.
  time.hardwareClockInLocalTime = true;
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
    # the Steam library on the Windows drive
    services.flatpak.overrides."com.valvesoftware.Steam".Context.filesystems = ["/mnt/games"];
    services.rbw-agent.enable = true;
  };
}
