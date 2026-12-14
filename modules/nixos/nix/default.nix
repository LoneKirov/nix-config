{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: {
  imports = [
    inputs.determinate.nixosModules.default
  ];

  config = let
    flake = "github:LoneKirov/nix-config";
  in {
    nix = {
      settings = {
        use-xdg-base-directories = true;
        auto-optimise-store = true;
        substituters = ["https://cache.kanto.casa"];
        trusted-public-keys = [(builtins.readFile ../../../keys/cache.pub)];
        # a cgroup per build, so systemd-cgtop shows each build's memory and I/O
        extra-experimental-features = ["cgroups"];
        use-cgroups = lib.mkDefault true;
      };
    };
    boot.loader.systemd-boot.configurationLimit = lib.mkDefault 10;
    system.autoUpgrade = {
      flake = lib.mkDefault flake;
      dates = lib.mkDefault "daily";
      allowReboot = true;
      randomizedDelaySec = "45min";
    };
    programs = {
      nh = {
        enable = true;
        flake = lib.mkDefault (
          if config.user.flakeCheckout != null
          then config.user.flakeCheckout
          else flake
        );
        # deletes old generations, unlike a plain gc; --keep leaves something
        # to roll back to even after weeks without a rebuild
        clean = {
          enable = lib.mkDefault true;
          extraArgs = lib.mkDefault "--keep-since 14d --keep 5";
        };
      };
    };
    # sudo on headless hosts authenticates with the forwarded ssh agent
    # (modules/nixos/pam.nix), so nh needn't ask for a password; a host that
    # uses a sudo password, such as a desktop, needs `-e auto`
    environment.sessionVariables.NH_ELEVATION_STRATEGY = lib.mkDefault "empty-password";
    environment.systemPackages = with pkgs; [
      dix
      nix-output-monitor
    ];
  };
}
