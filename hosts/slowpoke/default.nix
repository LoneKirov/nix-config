_: {
  imports = [
    ../../profiles/raspberry-pi-3
    ./nix.nix
    ./services
    ./tailscale.nix
    ./watchdog.nix
  ];

  # evaluating the flake takes this Pi hours of swapping
  upgrade.fromCI = true;

  system.stateVersion = "26.11";
  hardware.facter.reportPath = ./facter.json;
}
