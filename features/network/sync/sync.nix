{
  config,
  lib,
  options,
  pkgs,
  hostName,
  username,
  ...
}: let
  cfg = config.features.sync;
  user = config.users.users.${username};
  configDir = "${user.home}/.local/state/syncthing";
  hasCert = builtins.pathExists cfg.certFile;
  hasKey = builtins.pathExists cfg.keyFile;
  parsedId =
    if hasCert && hasKey
    then builtins.match "# ([A-Z2-7]{7}(-[A-Z2-7]{7}){7})\n-----BEGIN CERTIFICATE-----\n[A-Za-z0-9+/=\n]+\n-----END CERTIFICATE-----\n?" (builtins.readFile cfg.certFile)
    else null;
  deviceId = if parsedId != null then builtins.head parsedId else null;
  hasIdentity = deviceId != null;
  safePath = p:
    p != null
    && !(lib.hasPrefix "/" p)
    && !(lib.hasSuffix "/" p)
    && lib.all (part: part != "" && part != "." && part != "..") (lib.splitString "/" p);
  overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
  localShares = lib.filterAttrs (_: s: lib.elem hostName s.hosts) cfg.shares;
  sharePaths = lib.filter (p: p != null) (map (s: s.path) (builtins.attrValues localShares));
  reservedPaths = [".local/share/easync" ".local/state/easync" ".local/state/syncthing"];
  pathCount = builtins.length sharePaths;
  noOverlap =
    !(lib.any (p: lib.any (r: overlaps p r) reservedPaths) sharePaths)
    && lib.all (
      i:
        lib.all (
          j: i == j || !(overlaps (builtins.elemAt sharePaths i) (builtins.elemAt sharePaths j))
        ) (lib.range 0 (pathCount - 1))
    ) (lib.range 0 (pathCount - 1));
  peers = s: lib.filter (name: name != hostName && cfg.peers ? ${name}) (lib.unique s.hosts);
  shared = lib.filterAttrs (_: s: s.path != null && peers s != []) localShares;
  ready = hasIdentity && shared != {};
  devices = lib.getAttrs (lib.unique (lib.concatMap peers (builtins.attrValues shared))) cfg.peers;
  certStorePath =
    if builtins.hasContext cfg.certFile
    then cfg.certFile
    else "${/. + cfg.certFile}";
  easyncConfig = pkgs.writeText "easync.json" (builtins.toJSON {
    inherit hostName ready hasIdentity sharePaths;
    zstdShares = lib.mapAttrs (_: s: {
      inherit (s) path ignorePatterns keep;
    }) (lib.filterAttrs (_: s: s.mode == "zstd") localShares);
  });
  easync = pkgs.writeShellScriptBin "easync" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.easytier]}
    exec ${lib.getExe pkgs.python3} ${./easync.py} ${easyncConfig} "$@"
  '';
in {
  options.features.sync = {
    enable = lib.mkEnableOption "EasyTier 私网下通过 Syncthing 同步（支持 direct 直连与 zstd 整包交接）";
    certFile = lib.mkOption {
      internal = true;
      type = lib.types.str;
      default = "${config.secrets.path}/syncthing-${hostName}.pem";
    };
    keyFile = lib.mkOption {
      internal = true;
      type = lib.types.str;
      default = "${config.secrets.path}/syncthing-${hostName}.key";
    };
    deviceId = lib.mkOption {
      internal = true;
      readOnly = true;
      type = lib.types.nullOr lib.types.nonEmptyStr;
      default = deviceId;
    };
    shares = lib.mkOption {
      default = {};
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          mode = lib.mkOption {
            type = lib.types.enum ["direct" "zstd"];
            default = "direct";
          };
          path = lib.mkOption {
            type = lib.types.nullOr lib.types.nonEmptyStr;
            default = null;
          };
          hosts = lib.mkOption {
            type = lib.types.listOf lib.types.nonEmptyStr;
            default = [];
          };
          ignorePatterns = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
          };
          keep = lib.mkOption {
            type = lib.types.ints.positive;
            default = 5;
          };
        };
      });
    };
    peers = lib.mkOption {
      internal = true;
      default = {};
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          id = lib.mkOption {type = lib.types.nonEmptyStr;};
          address = lib.mkOption {type = lib.types.nonEmptyStr;};
        };
      });
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = [easync];
    assertions = [
      {
        assertion = hasCert == hasKey && (!hasCert || deviceId != null);
        message = "Syncthing identity for ${hostName} requires a valid .pem (# <device-id> header) and matching .key pair.";
      }
      {
        assertion = lib.all (id: builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]*" id != null) (builtins.attrNames cfg.shares);
        message = "Invalid sync share ID";
      }
      {
        assertion = lib.all (s: safePath s.path) (builtins.attrValues localShares);
        message = "Sync share path must be set and be a safe home-relative path";
      }
      {
        assertion = noOverlap;
        message = "Sync share paths must not overlap each other or internal easync/syncthing directories";
      }
    ];

    sops.secrets.syncthing-key = lib.mkIf ready {
      sopsFile = cfg.keyFile;
      format = "binary";
      key = "";
      restartUnits = ["syncthing.service"];
    };
    services.syncthing = lib.mkIf ready {
      enable = true;
      cert = certStorePath;
      key = config.sops.secrets.syncthing-key.path;
      user = username;
      group = user.group;
      dataDir = user.home;
      inherit configDir;
      settings = {
        devices = lib.mapAttrs (_: d: {
          inherit (d) id;
          addresses = ["tcp://${d.address}:22000"];
        }) devices;
        folders = lib.mapAttrs (
          id: r:
            if r.mode == "zstd"
            then {
              id = "easync-${id}";
              path = "${user.home}/.local/share/easync/${id}";
              type = "sendreceive";
              devices = peers r;
              fsWatcherDelayS = 5;
              versioning = null;
            }
            else {
              inherit id;
              path = "${user.home}/${r.path}";
              type = "sendreceive";
              devices = peers r;
              fsWatcherDelayS = 30;
              inherit (r) ignorePatterns;
              versioning = {
                type = "staggered";
                params = {
                  cleanInterval = "3600";
                  maxAge = "2592000";
                };
              };
            }
        ) shared;
        options = {
          listenAddresses = ["tcp://0.0.0.0:22000"];
          globalAnnounceEnabled = false;
          localAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
          urAccepted = -1;
        };
      };
    };
    systemd.services.syncthing = lib.mkIf ready {
      serviceConfig = {
        # 先以普通用户身份创建缺失的 ~/.local/state/syncthing 父目录，避免 +syncthing-copy-keys 以 root 抢占父目录属主。
        ExecStartPre = lib.mkBefore ["${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg configDir}"];
        UMask = "0077";
        IPAddressDeny = "any";
        IPAddressAllow = ["localhost"] ++ map (d: d.address) (builtins.attrValues devices);
      };
    };
    features = lib.optionalAttrs (options ? features.easytier) {
      easytier.allowedTCPPorts = lib.optional ready 22000;
    };
  };
}
