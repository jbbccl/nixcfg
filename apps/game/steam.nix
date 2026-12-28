{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.steam;
  scale = config.core.host.scale;
in {
  options.features.steam.enable = lib.mkEnableOption "Steam";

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
