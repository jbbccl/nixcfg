{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.awww;
in {
  options.features.awww.enable = lib.mkEnableOption "awww animated wallpaper engine";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.awww];
  };
}
