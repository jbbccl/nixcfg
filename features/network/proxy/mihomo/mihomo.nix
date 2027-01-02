{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.features.mihomo;
  secretFile = config.secrets.path + "/secrets.yaml";
  hasSecret = config.secrets.ignoreMissing || builtins.pathExists secretFile;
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
  directTarget = if cfg.multiInterface then "直连出口" else "DIRECT";
  yamlLines = lib.concatMapStrings (l: "  ${l}\n");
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
      cidr: "  - IP-CIDR,${cidr},${directTarget},no-resolve\n"
    ) cfg.extraDirectCidrs;
    DIRECT_TARGET_PLACEHOLDER = directTarget;
    AIRPORT_PROXY_PLACEHOLDER = if cfg.multiInterface then "代理出口" else "DIRECT";
    AIRPORT_DIALER_PLACEHOLDER = lib.optionalString cfg.multiInterface "\n      dialer-proxy: 代理出口";
    NET_IFACES_PROVIDER_PLACEHOLDER = lib.optionalString cfg.multiInterface (yamlLines [
      "Net_Ifaces:"
      "  type: file"
      "  path: /run/mihomo-ifaces/ifaces.yaml"
      "  interval: 60"
      "  health-check:"
      "    enable: true"
      "    # 纯 IP HTTPS 204：不依赖 DNS，且可识别未认证校园网/门户劫持"
      "    url: https://223.5.5.5/generate_204"
      "    interval: 30"
      "    lazy: false"
      "    expected-status: 204"
    ]);
    IFACE_GROUPS_PLACEHOLDER = lib.optionalString cfg.multiInterface (yamlLines [
      "- &iface_select {name: 直连出口, type: select, proxies: [自动出口], use: [Net_Ifaces], exclude-filter: '^系统默认$'}"
      "- {<<: *iface_select, name: 代理出口}"
      "- {name: 自动出口, type: fallback, use: [Net_Ifaces], max-failed-times: 1, hidden: true}"
    ]);
    GLOBAL_IFACE_GROUPS_PLACEHOLDER = lib.optionalString cfg.multiInterface "直连出口, 代理出口, ";
    DOMESTIC_DNS_PLACEHOLDER = yamlLines (
      if cfg.multiInterface
      then [
        "# 纯 IP DoH + 并发走指定出口与自动出口，避免主网卡未认证/断网时 DNS 卡死"
        "proxy-server-nameserver: ['https://223.5.5.5/dns-query#代理出口', 'https://223.6.6.6/dns-query#自动出口']"
        "direct-nameserver: &domestic ['https://223.5.5.5/dns-query#直连出口', 'https://223.6.6.6/dns-query#自动出口']"
      ]
      else [
        "proxy-server-nameserver: &domestic [https://223.5.5.5/dns-query, https://doh.pub/dns-query]"
        "direct-nameserver: *domestic"
      ]
    );
  };
  template = lib.replaceStrings (builtins.attrNames vars) (builtins.attrValues vars) (builtins.readFile ./config.yaml);
  updateIfaces = pkgs.writeShellApplication {
    name = "mihomo-update-ifaces";
    runtimeInputs = [pkgs.coreutils pkgs.diffutils pkgs.iproute2 pkgs.curl];
    text = builtins.readFile ./update-ifaces.sh;
  };
in {
  options.features.mihomo = {
    enable = lib.mkEnableOption "mihomo proxy";
    multiInterface = lib.mkEnableOption "动态物理网卡直连/代理分流出口";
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

      networking.networkmanager.dispatcherScripts = lib.mkIf cfg.multiInterface [
        {
          source = pkgs.writeShellScript "mihomo-ifaces-nm" ''
            case "$2" in
              up|dhcp4-change|dhcp6-change|connectivity-change) [ -e "/sys/class/net/$1/device" ] || exit 0 ;;
              down) ${pkgs.gnugrep}/bin/grep -qsF "\"$1\"" /run/mihomo-ifaces/ifaces.yaml || exit 0 ;;
              *) exit 0 ;;
            esac
            ${pkgs.systemd}/bin/systemctl start --no-block mihomo-ifaces.service 2>/dev/null || true
          '';
        }
      ];

      systemd.services = {
        mihomo = {
          # 启动时 Wi-Fi 可能还没有 IPv6 地址，仍需建立双栈 TUN。
          environment = {
            SKIP_SYSTEM_IPV6_CHECK = "1";
          } // lib.optionalAttrs cfg.multiInterface {
            SAFE_PATHS = "/run/mihomo-ifaces";
          };
          after = lib.mkForce (["network.target"] ++ lib.optional cfg.multiInterface "mihomo-ifaces.service");
          wants = lib.optional cfg.multiInterface "mihomo-ifaces.service";
          requires = lib.mkForce [];
          serviceConfig = {
            Restart = "on-failure";
            RestartSec = "3s";
          };
        };
      } // lib.optionalAttrs cfg.multiInterface {
        mihomo-ifaces = {
          description = "Refresh dynamic physical interface provider for Mihomo";
          after = ["network.target"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe updateIfaces;
          };
        };
      };
    })
  ];
}
