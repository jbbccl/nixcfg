{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.features.mihomo;
  secretFile = config.secrets.path + "/secrets.yaml";
  hasSecret = builtins.pathExists secretFile;
  active = cfg.enable && hasSecret;
  airports = import ../airports.nix {inherit config lib;};
  fakeIPv4 = host: {
    address = "198.18.0.${host}";
    prefixLength = 16;
  };
  # Chromium 会将 ULA 判为本地网络，导致扩展安装被拦截。
  fakeIPv6 = host: {
    address = "2001:2::${host}";
    prefixLength = 64;
  };
  cidr = net: "${net.address}/${toString net.prefixLength}";
  vars = {
    DNS_ENHANCED_MODE_PLACEHOLDER = cfg.dnsMode;
    FAKE_IP4_PLACEHOLDER = cidr (fakeIPv4 "1");
    FAKE_IP6_PLACEHOLDER = cidr (fakeIPv6 "1");
    TUN_EXCLUDE_UID_PLACEHOLDER = builtins.toJSON cfg.tun.excludeUid;
    TUN_EXCLUDE_INTERFACE_PLACEHOLDER = builtins.toJSON cfg.tun.excludeInterface;
    TUN_ROUTE_EXCLUDE_ADDRESS_PLACEHOLDER = builtins.toJSON (
      cfg.tun.routeExcludeAddress
      # 局域网组播和广播 (LocalSend / mDNS)
      ++ ["224.0.0.0/4" "255.255.255.255/32" "ff00::/8"]
    );
    EXTRA_DIRECT_RULES_PLACEHOLDER = lib.concatMapStrings (
      cidr: "  - IP-CIDR,${cidr},DIRECT,no-resolve\n"
    ) cfg.extraDirectCidrs;
  };
  template = lib.replaceStrings (builtins.attrNames vars) (builtins.attrValues vars) (builtins.readFile ./config.yaml);
in {
  options.features.mihomo = {
    enable = lib.mkEnableOption "mihomo proxy";
    dnsMode = lib.mkOption {
      type = lib.types.enum ["fake-ip" "redir-host"];
      default = "fake-ip";
      description = "DNS 解析模式 (fake-ip: 首开快/远端就近解析; redir-host: 纯真实 IP 减少副作用)";
    };
    extraDirectCidrs = lib.mkOption {
      type = lib.types.listOf lib.types.nonEmptyStr;
      default = [];
      description = "置顶直连的额外 IP CIDR 列表";
    };
    tun = {
      excludeUid = lib.mkOption {
        type = lib.types.listOf lib.types.ints.positive;
        default = [];
        description = "绕过 TUN 的非 root 用户 UID";
      };
      excludeInterface = lib.mkOption {
        type = lib.types.listOf lib.types.nonEmptyStr;
        default = [];
        description = "绕过 TUN 的网络接口名";
      };
      routeExcludeAddress = lib.mkOption {
        type = lib.types.listOf lib.types.nonEmptyStr;
        default = [];
        description = "从 TUN 自动路由中排除的额外 CIDR";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && !hasSecret) {
      warnings = ["features.mihomo: 缺少 ${secretFile}，已关闭 mihomo"];
    })
    (lib.mkIf active {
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
      # exclude-uid 跳过 TUN 策略路由，主路由表仍需把 Fake-IP 送回 Meta。
      networking.interfaces.Meta = lib.mkIf (cfg.dnsMode == "fake-ip" && cfg.tun.excludeUid != []) {
        ipv4.routes = [(fakeIPv4 "0")];
        ipv6.routes = [(fakeIPv6 "")];
      };

      systemd.services.mihomo = {
        # 启动时 Wi-Fi 可能还没有 IPv6 地址，仍需建立双栈 TUN。
        environment.SKIP_SYSTEM_IPV6_CHECK = "1";
        after = lib.mkForce ["network.target"];
        requires = lib.mkForce [];
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = "3s";
        };
      };
    })
  ];
}
