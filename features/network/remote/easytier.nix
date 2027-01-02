{
  config,
  lib,
  options,
  ...
}: let
  cfg = config.features.easytier;
  secretFile = config.secrets.path + "/secrets.yaml";
  hasSecret = config.secrets.ignoreMissing || builtins.pathExists secretFile;
  active = cfg.enable && hasSecret;
  env = [config.sops.templates."easytier-env".path];
  entry = cfg.relayTunnel != null;
  hasPeerSecrets = cfg.peerSecrets != [];
  # 固定 UID 供 mihomo tun.exclude-uid 绕过 TUN，保留原始 UDP 源端口以利 STUN/P2P 打洞
  easytierUid = 850;
  instance = config.services.easytier.instances.default;
  devName = instance.extraSettings.flags.dev_name;
in {
  options.features.easytier = {
    enable = lib.mkEnableOption "EasyTier 组网";
    allowedTCPPorts = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [];
      description = "仅在 EasyTier 接口放行的 TCP 端口";
    };
    allowedUDPPorts = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [];
      description = "仅在 EasyTier 接口放行的 UDP 端口";
    };
    ipv4 = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "本机虚拟 IP";
    };
    peers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "明文对端 URI 列表, 如公共服务器";
    };
    peerSecrets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "secrets.yaml 中 easytier 下的对端 key 名 (如 peer_lap)";
    };
    relayTunnel = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "入口机 Cloudflare Tunnel 名称 (如sh-tunnel); 设置后自动起 gw 并将隧道直转 127.0.0.1:11021";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && !hasSecret) {
      warnings = ["features.easytier: 缺少 ${secretFile}，已关闭 easytier"];
    })
    (lib.mkIf active {
      boot.kernelModules = ["tun"];

      users.users.easytier = {
        isSystemUser = true;
        uid = easytierUid;
        group = "easytier";
      };
      users.groups.easytier.gid = easytierUid;

      features = lib.optionalAttrs (options ? features.mihomo.tun) {
        mihomo.tun = {
          excludeUid = [easytierUid];
          excludeInterface = [devName];
          routeExcludeAddress = lib.optional (instance.settings.ipv4 != null) instance.settings.ipv4;
        };
      };

      # ─── secret ───────────────────────
      sops.secrets =
        {
          "easytier/network_name".sopsFile = config.secrets.path + "/secrets.yaml";
          "easytier/network_secret".sopsFile = config.secrets.path + "/secrets.yaml";
        }
        // lib.genAttrs (map (name: "easytier/${name}") cfg.peerSecrets) (_: {
          sopsFile = config.secrets.path + "/secrets.yaml";
        });
      sops.templates =
        {
          "easytier-env" = {
            restartUnits = ["easytier-default.service"] ++ lib.optional entry "easytier-gw.service";
            content = ''
              ET_NETWORK_NAME=${config.sops.placeholder."easytier/network_name"}
              ET_NETWORK_SECRET=${config.sops.placeholder."easytier/network_secret"}
            '';
          };
        }
        // lib.optionalAttrs hasPeerSecrets {
          "easytier-peers" = {
            restartUnits = ["easytier-default.service"];
            content = ''
              ET_PEERS=${lib.concatMapStringsSep "," (name: config.sops.placeholder."easytier/${name}") cfg.peerSecrets}
            '';
          };
        };

      # 避免 network-online 把 NetworkManager-wait-online 拖进 boot 关键链。
      systemd.services =
        {
          easytier-default = {
            wants = lib.mkForce ["network.target" "nss-lookup.target"];
            after = lib.mkForce ["network.target" "nss-lookup.target"];
            serviceConfig = {
              User = "easytier";
              Group = "easytier";
              AmbientCapabilities = ["CAP_NET_ADMIN" "CAP_NET_RAW"];
              CapabilityBoundingSet = ["CAP_NET_ADMIN" "CAP_NET_RAW"];
            };
          };
        }
        // lib.optionalAttrs entry {
          easytier-gw = {
            wants = lib.mkForce ["network.target" "nss-lookup.target"];
            after = lib.mkForce ["network.target" "nss-lookup.target"];
            serviceConfig = {
              User = "easytier";
              Group = "easytier";
            };
          };
        };

      # ─── instance ───────────────────────
      services.easytier = {
        enable = true;
        instances =
          {
            # 节点, 入口机自动前置本地 gw, 加密对端通过 ET_PEERS 环境变量合并追加
            default = {
              settings = {
                hostname = config.networking.hostName;
                ipv4 = cfg.ipv4;
                listeners = ["tcp://0.0.0.0:11010" "udp://0.0.0.0:11010"];
                peers =
                  lib.optionals entry ["tcp://127.0.0.1:11020" "udp://127.0.0.1:11020"]
                  ++ cfg.peers;
              };
              extraSettings.flags = {
                dev_name = "easytier0";
                need_p2p = true;
                # 晚高峰跨网 UDP 丢包缓解：UDP 流量走 FEC 前向纠错
                enable_udp_fec = true;
                enable_quic_proxy = false;
              };
              extraArgs = ["--bind-device" "false"];
              environmentFiles = env ++ lib.optional hasPeerSecrets config.sops.templates."easytier-peers".path;
            };
          }
          // lib.optionalAttrs entry {
            # gateway: 纯监听
            gw = {
              settings = {
                hostname = "${config.networking.hostName}-gw";
                listeners = ["tcp://127.0.0.1:11020" "udp://127.0.0.1:11020" "ws://127.0.0.1:11021"];
              };
              extraSettings.flags = {
                no_tun = true;
                private_mode = true; # 只服务 env 中声明的网络
              };
              extraArgs = ["--rpc-portal" "127.0.0.1:15889"];
              environmentFiles = env;
            };
          };
      };

      # ─── firewall ───────────────────────
      networking.firewall = {
        allowedUDPPorts = [11010];
        allowedTCPPorts = [11010];
        interfaces = lib.mkIf (cfg.allowedTCPPorts != [] || cfg.allowedUDPPorts != []) {
          ${devName} = {
            inherit (cfg) allowedTCPPorts allowedUDPPorts;
          };
        };
      };
    })

    # ─── tunnel ───────────────────────
    (lib.mkIf (active && entry) {
      assertions = [
        {
          assertion = options ? features.cloudflared;
          message = "features.easytier.relayTunnel requires features.cloudflared module";
        }
      ];
      features = lib.optionalAttrs (options ? features.cloudflared) {
        cloudflared = {
          enable = true;
          tunnelName = cfg.relayTunnel;
          default = "http://127.0.0.1:11021";
        };
      };
    })
  ];
}
