{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.qt;
  base = config.features.theme;
in {
  options.features.qt = {
    enable = lib.mkEnableOption "Qt theming";
    style = lib.mkOption {
      type = lib.types.str;
      default = "kvantum";
    };
    kvantumName = lib.mkOption {
      type = lib.types.str;
      default = "catppuccin-macchiato-blue";
    };
    kvantumPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.catppuccin-kvantum.override {
        variant = "macchiato";
        accent = "blue";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      qt = {
        enable = true;
        platformTheme.name = "gtk3";
        style.name = cfg.style;

        kvantum = lib.mkIf (cfg.style == "kvantum") {
          enable = true;
          themes = [cfg.kvantumPackage];
          settings.General.theme = cfg.kvantumName;
        };
      };

      xdg.configFile."kdeglobals" = {
        force = true;
        text = ''
          [Icons]
          Theme=${base.iconThemeName}

          [General]
          TerminalApplication=${toString (config.environment.sessionVariables.TERMINAL or "xterm")}
          TerminalService=false

          [UiSettings]
          ColorScheme=BreezeDark
        '';
      };
    };
  };
}
