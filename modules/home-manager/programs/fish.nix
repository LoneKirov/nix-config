{
  lib,
  pkgs,
  ...
}: {
  programs.fish = {
    enable = lib.mkDefault true;
    interactiveShellInit = ''
      set fish_greeting
    '';
    # kanto-push is a script in this flake's devenv; host directories match
    # nixosConfigurations, and listing them is instant where a nix eval isn't
    completions.kanto-push = ''
      complete -c kanto-push -f -a '(path basename $DEVENV_ROOT/hosts/*/)'
    '';
    plugins = [
      {
        name = "autopair";
        inherit (pkgs.fishPlugins.autopair) src;
      }
    ];
  };
}
