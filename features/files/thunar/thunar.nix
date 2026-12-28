{
  config,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.thunar;
in {
  options.features.thunar.enable = lib.mkEnableOption "thunar file manager";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.wm.fileManager) {
      wm.fileManager = lib.mkDefault ["thunar"];
    };

    programs.thunar.enable = true;
    services.gvfs.enable = true;
    services.tumbler.enable = true;

    # gvfsd-metadata 在本机易高 CPU/内存膨胀，引发 Thunar/tumbler/portal 同步查询 25s 超时卡死
    # systemd.user.services.gvfs-metadata.enable = false;

    # home-manager 的 xdg.mimeApps 在本机没启用
    xdg.mime.defaultApplications."inode/directory" = "thunar.desktop";

    home-manager.users.${username} = {
      xdg.configFile."Thunar/uca.xml" = {
        force = true;
        source = ./uca.xml;
      };
    };
  };
}
