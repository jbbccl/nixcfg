{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.xdg;
in {
  options.features.xdg.enable = lib.mkEnableOption "XDG portals for WM";

  config = lib.mkIf cfg.enable {
    xdg = {
      mime.enable = true;
      menus.enable = true;
    };
    xdg.portal = {
      enable = true;
      xdgOpenUsePortal = true;
    };
  };
}
