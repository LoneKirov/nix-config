{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  niri = osConfig.programs.niri.enable or false;
  dux-shell = osConfig.programs.dux-shell.enable or false;
  gui = config.host.gui;
  fish = config.programs.fish.enable or false;
  isWSL = config.host.wsl;
in {
  config = {
    home.packages = lib.mkIf (niri && config.programs.wezterm.enable) [pkgs.wl-clipboard-rs];
    # wezterm.default_ssh_domains() makes an SSHMUX domain for every Host in
    # ~/.ssh/config. These entries let the DMS launcher attach to one, and
    # matching against the inventory leaves out the .lan aliases.
    xdg.desktopEntries = lib.mkIf (gui && config.programs.wezterm.enable) (lib.mapAttrs' (name: _:
        lib.nameValuePair "wezterm-sshmux-${name}" {
          name = "SSHMUX ${name}";
          genericName = "WezTerm mux on ${name}";
          exec = "${lib.getExe config.programs.wezterm.package} connect SSHMUX:${name}";
          icon = "org.wezfurlong.wezterm";
        })
      (lib.filterAttrs (name: _: config.programs.ssh.settings ? ${name}) (osConfig.hosts or {})));
    programs.wezterm = let
      # standalone home-manager gets pkgs from the flake using it, whose
      # nixpkgs may differ, so the headless build comes from this flake's
      # packages to match the copy in lonekirov.cachix.org
      wezterm =
        if gui
        then pkgs.wezterm
        else inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.wezterm-headless;
      mkLuaInline = lib.generators.mkLuaInline;
    in
      lib.mkMerge [
        {
          enable = lib.mkDefault true;
          package = wezterm;
        }
        # fonts
        {
          settings.font =
            if isWSL
            then
              mkLuaInline ''
                wezterm.font_with_fallback {
                  'Maple Mono NF CN',
                  'JetBrainsMono Nerd Font',
                }
              ''
            else
              mkLuaInline ''
                wezterm.font_with_fallback {
                  'Maple Mono NF CN',
                  'JetBrainsMono NF',
                  'Noto Color Emoji',
                }
              '';
        }
        # keybinds
        {
          settings = {
            leader = {
              key = "a";
              mods = "CTRL";
              timeout_milliseconds = 2000;
            };
            keys = [
              {
                key = "[";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.ActivateCopyMode";
              }
              {
                key = "c";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.SpawnTab('CurrentPaneDomain')";
              }
              {
                key = "n";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.ActivateTabRelative(1)";
              }
              {
                key = "p";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.ActivateTabRelative(-1)";
              }
              {
                key = "w";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.ShowTabNavigator";
              }
              {
                key = "&";
                mods = "LEADER|SHIFT";
                action = mkLuaInline "wezterm.action.CloseCurrentTab({ confirm = true })";
              }
              {
                key = " ";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.ShowLauncher";
              }
              {
                key = "d";
                mods = "LEADER";
                action = mkLuaInline "wezterm.action.DetachDomain('CurrentPaneDomain')";
              }
            ];
          };
        }
        # tab bar
        {
          settings = {
            tab_bar_at_bottom = true;
            hide_tab_bar_if_only_one_tab = true;
            use_fancy_tab_bar = true;
          };
          extraConfig = ''
            wezterm.on('format-tab-title', function(tab)
              local pane = tab.active_pane
              local title = pane.title
              if pane.domain_name then
                title = title .. ' - (' .. pane.domain_name .. ')'
              end
              return title
            end)
          '';
        }
        # domains
        (lib.mkIf (! isWSL) {
          settings = {
            unix_domains = [{name = "unix";}];
          };
        })
        {
          settings = {
            ssh_domains = mkLuaInline ''
              (function ()
                local ssh_domains = {};
                for _, dom in ipairs(wezterm.default_ssh_domains()) do
                  dom.assume_shell = 'Posix'
                  table.insert(ssh_domains, dom)
                end
                return ssh_domains;
              end)()
            '';
          };
        }
        # DMS theme
        (lib.mkIf dux-shell {
          settings = {
            window_background_opacity = 0.7;
            color_scheme = "dank-theme";
          };
          extraConfig = ''
            wezterm.add_to_config_reload_watch_list(wezterm.config_dir .. "/colors/dank-theme.toml")
          '';
        })
        (lib.mkIf (fish && (! isWSL)) {
          settings = {
            default_prog = [(lib.getExe pkgs.fish)];
          };
        })
        # WSL
        (lib.mkIf isWSL {
          settings = {
            window_decorations = "RESIZE";
            window_background_opacity = 0.8;
          };
        })
      ];
  };
}
