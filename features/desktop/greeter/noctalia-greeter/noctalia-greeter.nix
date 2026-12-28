{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.noctalia-greeter;
in {
  options.features.noctalia-greeter.enable = lib.mkEnableOption "noctalia-greeter";

  config = lib.mkIf cfg.enable {
    services.displayManager.noctalia-greeter = {
      enable = true;
      settings = {
        user.default = "${username}";
        appearance = {
          scheme = "Catppuccin";
        };
        cursor = {
          theme = config.features.theme.cursorName or "Adwaita";
          size = config.features.theme.cursorSize or 24;
        };
        keyboard = {
          layout = "us";
        };
      };
    };
  };
}
