{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  inherit (config.features) sunshine moonlight;
  sunshineTCP = [ 47984 47989 47990 48010 ];
  sunshineUDP = [ 47998 47999 48000 48002 48010 ];
in {
  options.apps.services.remote.private.streaming.enable = lib.mkOption {
    type = lib.types.bool;
    visible = false;
    default = sunshine.enable || moonlight.enable;
    defaultText = lib.literalExpression "sunshine.enable || moonlight.enable";
    description = "兼容旧配置，显式设为 false 可关闭所有串流功能";
  };
  options.features.sunshine.enable = lib.mkEnableOption "sunshine";
  options.features.moonlight.enable = lib.mkEnableOption "moonlight";

  config = lib.mkIf config.apps.services.remote.private.streaming.enable (lib.mkMerge [
    # 客户端
    (lib.mkIf moonlight.enable {
      environment.systemPackages = [ pkgs.moonlight-qt ];
    })

    # 服务端
    (lib.mkIf sunshine.enable {
      services.sunshine = {
        enable = true;
        capSysAdmin = true;
        autoStart = false;
        # openFirewall = true;
      };
      services.avahi.nssmdns4 = lib.mkDefault true;

      features = lib.optionalAttrs (options ? features.easytier) {
        easytier.allowedTCPPorts = sunshineTCP;
        easytier.allowedUDPPorts = sunshineUDP;
      };
      # nftables 通配 Wi-Fi 接口（wlp*/wlan*/wlx*），供手机热点串流
      networking.firewall.extraInputRules = ''
        iifname "wl*" tcp dport { ${lib.concatMapStringsSep ", " toString sunshineTCP} } accept
        iifname "wl*" udp dport { ${lib.concatMapStringsSep ", " toString sunshineUDP} } accept
      '';
    })
  ]);
}
