{
  imports = [
    ./btrfs.nix
    ./disk-config.nix
    ./framework-amd-ai-300-series
    ./services
  ];

  boot.binfmt.emulatedSystems = ["aarch64-linux"];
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
