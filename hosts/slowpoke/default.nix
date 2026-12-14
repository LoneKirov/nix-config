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
  # sudo uses the forwarded ssh agent (modules/nixos/pam.nix)
  user.passwordSopsFile = null;

  system.stateVersion = "26.11";
  hardware.facter.reportPath = ./facter.json;
}
