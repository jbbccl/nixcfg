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
  options.features.sunshine.enable = lib.mkEnableOption "sunshine";
  options.features.moonlight.enable = lib.mkEnableOption "moonlight";

  config = lib.mkMerge [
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
  ];
}
