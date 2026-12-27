{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.apps.services.remote.cloudflared;
  unit = "cloudflared-tunnel-${cfg.tunnelName}";
  secretName = "cloudflared-${cfg.tunnelName}";
  health = "${unit}-health";
  metricsAddr = "127.0.0.1:20241";
in {
  options.apps.services.remote.cloudflared = {
    enable = lib.mkEnableOption "shared cloudflared tunnel";

    tunnelName = lib.mkOption {
      type = lib.types.str;
      default = "sh-tunnel";
      description = "Cloudflare Tunnel 名称 (对应 secrets 目录下的 cloudflared-<tunnelName>.json)";
    };

    ingress = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      description = "cloudflared ingress rules: hostname -> origin URL";
    };

    default = lib.mkOption {
      type = lib.types.str;
      default = "http_status:404";
      description = "默认转发目标 (专用隐蔽隧道可直接指向本机服务，避免明文域名进 nix store)";
    };
  };

  config = lib.mkIf cfg.enable {
    apps.services = lib.optionalAttrs (options ? apps.services.proxy.mihomo.tun) {
      proxy.mihomo.tun.routeExcludeAddress = [
        "198.41.192.0/24"
        "198.41.200.0/24"
        "2606:4700:a0::/123"
        "2606:4700:a8::/123"
      ];
    };

    sops.secrets.${secretName} = {
      sopsFile = config.secrets.path + "/${secretName}.json";
      format = "json";
      key = "";
    };

    services.cloudflared = {
      enable = true;
      tunnels.${cfg.tunnelName} = {
        credentialsFile = config.sops.secrets.${secretName}.path;
        # 国内网络 UDP 7844 (QUIC) 常被阻断，auto 回退慢且易被健康检查打断，固定 HTTP/2
        protocol = "http2";
        inherit (cfg) ingress default;
      };
    };

    # 改为开机 20s 后由 timer 拉起, 失败按 5s 重试
    systemd.services.${unit} = {
      wantedBy = lib.mkForce [];
      wants = lib.mkForce ["network.target"];
      after = lib.mkForce ["network.target"];
      serviceConfig = {
        RestartSec = lib.mkForce "5s";
        # 隧道已注册连接时 SIGTERM 偶尔不退, 5s 后强杀
        TimeoutStopSec = lib.mkForce "5s";
      };
      # 不指定时 cloudflared 会自己顺延挑端口(20241 被占就用 20242), 健康检查会找不到它
      environment.TUNNEL_METRICS = metricsAddr;
    };
    systemd.timers.${unit} = {
      wantedBy = ["timers.target"];
      timerConfig.OnBootSec = "20s";
    };


    systemd.services.${health} = {
      script = ''
        ${lib.getExe pkgs.curl} -sf --max-time 5 http://${metricsAddr}/ready && exit 0
        ${config.systemd.package}/bin/systemctl --no-block restart ${unit}
      '';
      serviceConfig.Type = "oneshot";
    };
    systemd.timers.${health} = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "3min";
        OnUnitActiveSec = "3min";
      };
    };
  };
}
