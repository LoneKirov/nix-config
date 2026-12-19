{
  config,
  inputs,
  lib,
  ...
}: {
  imports = [inputs.sops-nix.nixosModules.sops];

  sops = {
    # restarts restartUnits with systemctl, not the activation restart list
    # NixOS deprecated in 26.05
    useSystemdActivation = true;

    age = {
      # a post-quantum age identity, backed up in hosts/<host>/age-key.sops.yaml
      keyFile = lib.mkDefault "${lib.optionalString config.preservation.enable config.persist.mountpoint}/var/lib/sops-nix/key.txt";
      # defaults to the ssh host key, converted to a classical age identity that
      # no file is encrypted to
      sshKeyPaths = lib.mkDefault [];
    };
  };
}
