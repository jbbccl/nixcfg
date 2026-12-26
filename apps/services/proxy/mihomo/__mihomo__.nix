{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.apps.services.proxy.mihomo;
  airports = import ../airports.nix {inherit config lib;};
  tunTable = 2022;
  tunRule = 9000;
  fakeIpRule = tunRule - 100;
  template =
    lib.replaceStrings
    ["DNS_ENHANCED_MODE_PLACEHOLDER" "TUN_TABLE_PLACEHOLDER" "TUN_RULE_PLACEHOLDER"]
    [cfg.dnsMode (toString tunTable) (toString tunRule)]
    (builtins.readFile ./config.yaml);
in {
  options.apps.services.proxy.mihomo = {
    enable = lib.mkEnableOption "mihomo proxy, rm -rf /var/lib/private/mihomo/rules";
    dnsMode = lib.mkOption {
      type = lib.types.enum ["fake-ip" "redir-host"];
      default = "fake-ip";
      description = "DNS 解析模式 (fake-ip: 首开快/远端就近解析; redir-host: 纯真实 IP 减少副作用)";
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets = airports.secrets;

    sops.templates."mihomo-config.yaml" = {
      owner = "root";
      group = "root";
      mode = "0400";
      content = airports.substitute template;
      restartUnits = ["mihomo.service"];
    };

    services.mihomo = {
      enable = true;
      configFile = config.sops.templates."mihomo-config.yaml".path;
      webui = pkgs.metacubexd;
      tunMode = true;
    };
    networking.firewall.trustedInterfaces = ["Meta"];

    systemd.services.mihomo = {
      # 启动时 Wi-Fi 可能还没有 IPv6 地址，仍需建立双栈 TUN。
      environment.SKIP_SYSTEM_IPV6_CHECK = "1";
      after = lib.mkForce ["network.target"];
      requires = lib.mkForce [];
      # 仅因 fake-ip 模式所需：让绕过 TUN 的服务(如 easytier UID 850) 访问 fake-ip 时仍走 Meta 代理，
      # 避免直连被墙中继域名超时/RST，同时保持真实 IP 的 STUN/P2P 仍按 tunRule 直连。
      postStart = lib.optionalString (cfg.dnsMode == "fake-ip") ''
        ${pkgs.iproute2}/bin/ip -4 rule del pref ${toString fakeIpRule} 2>/dev/null || true
        ${pkgs.iproute2}/bin/ip -4 rule add pref ${toString fakeIpRule} to 198.18.0.0/16 lookup ${toString tunTable}
        ${pkgs.iproute2}/bin/ip -6 rule del pref ${toString fakeIpRule} 2>/dev/null || true
        ${pkgs.iproute2}/bin/ip -6 rule add pref ${toString fakeIpRule} to 2001:2::/64 lookup ${toString tunTable}
      '';
      postStop = lib.optionalString (cfg.dnsMode == "fake-ip") ''
        ${pkgs.iproute2}/bin/ip -4 rule del pref ${toString fakeIpRule} 2>/dev/null || true
        ${pkgs.iproute2}/bin/ip -6 rule del pref ${toString fakeIpRule} 2>/dev/null || true
      '';
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "3s";
      };
    };
  };
}
