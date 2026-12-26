{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.apps.toolkits.packages;
in {
  options.apps.toolkits.packages.enable = lib.mkEnableOption "general desktop app packages";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = with pkgs; [
      imhex
      obsidian
      libreoffice
      # 不要浏览器源, 省掉 cef (0.4G)
      (obs-studio.override {browserSupport = false;})
      gearlever
      qbittorrent-enhanced
      xfce4-taskmanager
      xeyes
      bubblewrap
      mariadb.client
      freerdp
      aria2
    ];
  };
}
