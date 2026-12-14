{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.shell._noctalia;
in {
  options.desktop.shell._noctalia.enable = lib.mkEnableOption "noctalia shell (bar, launcher, wallpaper, lock, notif)";

  config = lib.mkIf cfg.enable {
    programs.noctalia.enable = true;

    services = lib.mkDefault {
      upower.enable = true;
      power-profiles-daemon.enable = true;
    };
    home-manager.users.${username} = {
      xdg.configFile."noctalia" = {
        force = true;
        recursive = true;
        source = ./config;
      };
      xdg.dataFile."noctalia/plugins/netmgr" = {
        force = true;
        recursive = true;
        source = ./plugins/netmgr;
      };
    };
  };
}
