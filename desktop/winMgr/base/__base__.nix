{
  config,
  lib,
  pkgs,
  ...
}: let
  anyWm = (config.features.niri.enable or false) || (config.features.labwc.enable or false);
in {
  imports = [
    ./polkit.nix
    ./xdg.nix
    ./xwayland.nix
  ];

  config = lib.mkIf anyWm {
    features.polkit.enable = lib.mkDefault true;
    features.xdg.enable = lib.mkDefault true;
    features.xwayland.enable = lib.mkDefault true;

    environment.systemPackages = with pkgs; [
      wl-clipboard
    ];

    programs.uwsm.enable = true;

    environment.sessionVariables.NIXOS_OZONE_WL = "1";
    # target 没有 StopTimeoutSec; 会话收尾由 user manager 的默认停止超时兜底
    systemd.user.settings.Manager.DefaultTimeoutStopSec = 3;
  };
}
