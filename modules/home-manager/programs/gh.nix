{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: {
  imports = [inputs.jj-gh.homeManagerModules.default];

  config = {
    programs = {
      gh = {
        enable = lib.mkDefault true;
        settings.git_protocol = "ssh";
      };
      jujutsu.gh = lib.mkIf config.programs.gh.enable {
        enable = lib.mkDefault config.programs.jujutsu.enable;
        package = lib.mkDefault inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.jj-gh;
        aliases = {
          pr = "pr";
        };
        settings = {
          auto_merge_method = "squash";
          nerdfonts = true;
        };
      };
      # jj-gh deprecates `auto_merge = true` for "infer", but its home-manager
      # module still types the option as a boolean, so set it in the raw table.
      jujutsu.settings.jj-gh = lib.mkIf config.programs.jujutsu.gh.enable {
        auto_merge = "infer";
      };
    };
  };
}
