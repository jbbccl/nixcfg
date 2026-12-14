{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.apps.game.steam;
in {
  options.apps.game.steam.enable = lib.mkEnableOption "Steam";

  config = lib.mkIf cfg.enable {
    programs.steam = {
      enable = true;
      extraCompatPackages = [pkgs.proton-ge-bin];
    };
  };
}
