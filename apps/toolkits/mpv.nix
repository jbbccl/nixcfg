{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.toolkits.mpv;
in {
  options.apps.toolkits.mpv.enable = lib.mkEnableOption "mpv media player";

  config = lib.mkIf cfg.enable {
    xdg.mime.defaultApplications = lib.genAttrs [
      "video/mp4"
      "video/x-matroska"
      "video/webm"
      "video/x-msvideo"
      "video/quicktime"
      "video/x-flv"
      "video/mpeg"
      "video/ogg"
    ] (_: "mpv.desktop");

    home-manager.users.${username}.programs.mpv = {
      enable = true;
      scripts = with pkgs.mpvScripts; [
        uosc
        thumbfast
        mpris
      ];
      config = {
        profile = "high-quality";
        vo = "gpu-next";
        hwdec = "auto-safe";

        # uosc 接管界面
        osc = false;
        osd-bar = false;
        border = false;
        osd-font = "Maple Mono NF CN";

        save-position-on-quit = true;
        keep-open = true;
        autofit-larger = "90%x90%";
        screenshot-directory = "~/Pictures/mpv";
        screenshot-format = "png";

        slang = "zh,zh-CN,chs,sc,chi,zho,en,eng";
        alang = "ja,jpn,zh,zh-CN,en,eng";
        sub-auto = "fuzzy";
        sub-font = "Source Han Sans SC";
        sub-font-size = 44;
      };
      bindings = {
        WHEEL_UP = "add volume 5";
        WHEEL_DOWN = "add volume -5";
        MBTN_RIGHT = "script-binding uosc/menu";
        tab = "script-binding uosc/toggle-ui";
      };
    };
  };
}
