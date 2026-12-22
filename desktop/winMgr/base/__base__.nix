{
  config,
  lib,
  pkgs,
  ...
}: let
  wm = config.desktop.winMgr;
  anyWm = (wm.niri.enable or false) || (wm.labwc.enable or false);
in {
  imports = [
    ./polkit.nix
    ./xdg.nix
    ./xwayland.nix
  ];

  config = lib.mkIf anyWm {
    desktop.winMgr.base.polkit.enable = lib.mkDefault true;
    desktop.winMgr.base.xdg.enable = lib.mkDefault true;
    desktop.winMgr.base.xwayland.enable = lib.mkDefault true;

    environment.systemPackages = with pkgs; [
      wl-clipboard
    ];

    programs.uwsm.enable = true;

    environment.sessionVariables.NIXOS_OZONE_WL = "1";
    # target 没有 StopTimeoutSec; 会话收尾由 user manager 的默认停止超时兜底
    systemd.user.settings.Manager.DefaultTimeoutStopSec = 3;
  };
}
