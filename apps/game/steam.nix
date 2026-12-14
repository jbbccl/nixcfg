{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.apps.game.steam;
  scale = lib.attrByPath ["desktop" "winMgr" "base" "xwayland" "scale"] 1.0 config;
in {
  options.apps.game.steam.enable = lib.mkEnableOption "Steam";

  config = lib.mkIf cfg.enable {
    programs.steam = {
      enable = true;
      extraCompatPackages = [pkgs.proton-ge-bin];
    };

    environment.sessionVariables = lib.mkIf (scale != 1.0) {
      STEAM_FORCE_DESKTOPUI_SCALING = toString scale;
    };
  };
}
