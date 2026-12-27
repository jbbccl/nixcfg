{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.apps.services.remote.private.streaming;
  sunshineTCP = [ 47984 47989 47990 48010 ];
  sunshineUDP = [ 47998 47999 48000 48002 48010 ];
in {
  options.apps.services.remote.private.streaming.enable = lib.mkOption {
    type = lib.types.bool;
    visible = false;
    default = cfg.sunshine || cfg.moonlight;
    defaultText = lib.literalExpression "cfg.sunshine || cfg.moonlight";
    description = "兼容旧配置，显式设为 false 可关闭所有串流功能";
  };
  options.apps.services.remote.private.streaming.sunshine =
    lib.mkEnableOption "sunshine";
  options.apps.services.remote.private.streaming.moonlight =
    lib.mkEnableOption "moonlight";

  config = lib.mkIf cfg.enable (lib.mkMerge [
    # 客户端
    (lib.mkIf cfg.moonlight {
      environment.systemPackages = [ pkgs.moonlight-qt ];
    })

    # 服务端
    (lib.mkIf cfg.sunshine {
      services.sunshine = {
        enable = true;
        capSysAdmin = true;
        autoStart = false;
        # openFirewall = true;
      };
      services.avahi.nssmdns4 = lib.mkDefault true;

      networking.firewall = {
        interfaces.easytier0 = {
          allowedTCPPorts = sunshineTCP;
          allowedUDPPorts = sunshineUDP;
        };
        # nftables 通配 Wi-Fi 接口（wlp*/wlan*/wlx*），供手机热点串流
        extraInputRules = ''
          iifname "wl*" tcp dport { ${lib.concatMapStringsSep ", " toString sunshineTCP} } accept
          iifname "wl*" udp dport { ${lib.concatMapStringsSep ", " toString sunshineUDP} } accept
        '';
      };
    })
  ]);
}
