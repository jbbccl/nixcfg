{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.apps.services.remote.private.vnc;
  etEnable = lib.attrByPath ["apps" "services" "remote" "private" "easytier" "enable"] false config;
  etCidr = lib.attrByPath ["apps" "services" "remote" "private" "easytier" "ipv4"] null config;
  # easytier.ipv4 是 CIDR (10.144.144.1/24)，--listen 只要裸地址
  etIp =
    if (!etEnable) || etCidr == null
    then "127.0.0.1"
    else lib.head (lib.splitString "/" etCidr);
in {
  options.apps.services.remote.private.vnc = {
    enable = lib.mkEnableOption "wayvnc + novnc";
    auto = lib.mkEnableOption "自启动";
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      environment.systemPackages = with pkgs; [
        wayvnc
        novnc
      ];

      home-manager.users.${username}.xdg.configFile."wayvnc/config".text = ''
        address=127.0.0.1
        port=5900
        xkb_layout=us
        xkb_variant=
        xkb_options=
      '';
    }

    (lib.mkIf cfg.auto {
      systemd.user.services.wayvnc = {
        description = "WayVNC (127.0.0.1:5900)";
        wantedBy = ["graphical-session.target"];
        partOf = ["graphical-session.target"];
        after = ["graphical-session.target"];
        unitConfig = {
          ConditionEnvironment = "WAYLAND_DISPLAY";
          StartLimitBurst = 3;
        };
        serviceConfig = {
          ExecStart = "${pkgs.wayvnc}/bin/wayvnc -r 127.0.0.1 5900";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };

      systemd.services.novnc = {
        description = "noVNC proxy ${etIp}:6080 -> 127.0.0.1:5900";
        wantedBy = ["multi-user.target"];
        after = ["network.target" "easytier-default.service"];
        path = [pkgs.procps];
        serviceConfig = {
          ExecStart = "${lib.getExe pkgs.novnc} --vnc 127.0.0.1:5900 --listen ${etIp}:6080";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })
  ]);
}