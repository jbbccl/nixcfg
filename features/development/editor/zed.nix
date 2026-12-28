{
  config,
  lib,
  username,
  ...
}: let
  cfg = config.features.zed;
  font = config.features.theme.fontName or "monospace";
in {
  options.features.zed.enable = lib.mkEnableOption "Zed GUI editor";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.programs.zed-editor = {
      enable = true;
      extensions = [
        "catppuccin"
        "nix"
        "git-firefly"
        "html"
        "make"
      ];
      userSettings = {
        base_keymap = "VSCode";
        theme = {
          mode = "dark";
          light = "Ayu Light";
          dark = "Catppuccin Macchiato";
        };
        buffer_font_family = font;
        ui_font_family = font;
        buffer_font_size = 19;
        ui_font_size = 17;
        terminal.font_size = 17;
        disable_ai = true;
        minimap.show = "always";
        mouse_wheel_zoom = false;
        git.date_format = "locale";
        telemetry = {
          metrics = false;
          anthropic_retention = false;
        };
        languages.Nix.indent_guides = {
          enabled = true;
          line_width = 1;
          coloring = "indent_aware";
          background_coloring = "indent_aware";
        };
      };
    };
  };
}
