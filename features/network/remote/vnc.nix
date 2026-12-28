{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.features.vnc;
  etEnable = config.features.easytier.enable or false;
  etCidr = config.features.easytier.ipv4 or null;
  useEasyTier = etEnable && etCidr != null;
  # 监听 0.0.0.0 避免开机时 easytier0 IP 未就绪导致绑定失败；外部访问由下方 easytier 接口防火墙限制
  listenAddr =
    if useEasyTier
    then "0.0.0.0"
    else "127.0.0.1";
in {
  options.features.vnc = {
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
      networking.firewall.interfaces = lib.mkIf useEasyTier {
        ${config.services.easytier.instances.default.extraSettings.flags.dev_name}.allowedTCPPorts = [6080];
      };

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
        description = "noVNC proxy ${listenAddr}:6080 -> 127.0.0.1:5900";
        wantedBy = ["multi-user.target"];
        after = ["network.target"];
        path = [pkgs.procps];
        serviceConfig = {
          DynamicUser = true;
          ExecStart = "${lib.getExe pkgs.novnc} --vnc 127.0.0.1:5900 --listen ${listenAddr}:6080";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })
  ]);
}
