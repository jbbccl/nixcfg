{
  pkgs,
  username,
  lib,
  options,
  config,
  ...
}: let
  cfg = config.features.vnc;
  etEnable = config.features.easytier.enable or false;
  etCidr = config.features.easytier.ipv4 or null;
  useEasyTier = etEnable && etCidr != null;
  # 避免开机时 EasyTier 地址尚未就绪导致绑定失败。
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
      features = lib.optionalAttrs (options ? features.easytier) {
        easytier.allowedTCPPorts = lib.optional (!cfg.auto || useEasyTier) 6080;
      };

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
