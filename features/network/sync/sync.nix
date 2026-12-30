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
  safePath = p:
    p != null
    && !(lib.hasPrefix "/" p)
    && !(lib.hasSuffix "/" p)
    && lib.all (part: part != "" && part != "." && part != "..") (lib.splitString "/" p);
  overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
  localShares = lib.filterAttrs (_: s: lib.elem hostName s.hosts) cfg.shares;
  sharePaths = lib.filter (p: p != null) (map (s: s.path) (builtins.attrValues localShares));
  reservedPaths = [".local/share/easync" ".local/state/easync" ".local/state/syncthing"];
  folderId = id: s: if s.mode == "zstd" then "easync-${id}" else id;
  noOverlap =
    lib.lists.allUnique sharePaths
    && lib.all (p: !(lib.any (overlaps p) reservedPaths) && !(lib.any (lib.hasPrefix "${p}/") sharePaths)) sharePaths;
  peers = s: lib.filter (name: name != hostName && cfg.peers ? ${name}) (lib.unique s.hosts);
  ready = localShares != {};
  devices = lib.getAttrs (lib.unique (lib.concatMap peers (builtins.attrValues localShares))) cfg.peers;
  easyncConfig = pkgs.writeText "easync.json" (builtins.toJSON {
    inherit hostName ready sharePaths;
    peers = devices;
    managedFolders = lib.concatMap (id: [id "easync-${id}"]) (builtins.attrNames cfg.shares);
    folders = lib.mapAttrs' (id: s: let
      archive = s.mode == "zstd";
    in lib.nameValuePair (folderId id s) {
      path = if archive then "${user.home}/.local/share/easync/${id}" else "${user.home}/${s.path}";
      type = "sendreceive";
      hosts = peers s;
      fsWatcherDelayS = if archive then 5 else 30;
      ignorePatterns = if archive then null else s.ignorePatterns;
      versioning = if archive then {type = "";} else {
        type = "staggered";
        params = {
          cleanInterval = "3600";
          maxAge = "2592000";
        };
      };
    }) localShares;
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
    introducer = lib.mkEnableOption "作为 Syncthing 介绍人";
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
          introducer = lib.mkEnableOption "远端介绍人";
          address = lib.mkOption {type = lib.types.nonEmptyStr;};
        };
      });
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = [easync];
    assertions = [
      {
        assertion = lib.count (d: d.introducer) (builtins.attrValues devices) + (if cfg.introducer then 1 else 0) <= 1;
        message = "At most one Syncthing introducer is allowed";
      }
      {
        assertion = lib.all (id: builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]*" id != null) (builtins.attrNames cfg.shares);
        message = "Invalid sync share ID";
      }
      {
        assertion = lib.lists.allUnique (lib.mapAttrsToList folderId localShares);
        message = "Generated sync folder IDs must be unique";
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

    services.syncthing = lib.mkIf ready {
      enable = true;
      overrideDevices = false;
      overrideFolders = false;
      user = username;
      group = user.group;
      dataDir = user.home;
      inherit configDir;
      settings.options = {
        listenAddresses = ["tcp://0.0.0.0:22000"];
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        urAccepted = -1;
      };
    };
    systemd.services.syncthing-init = lib.mkIf ready {
      postStart = "${easync}/bin/easync _configure";
      # Updating listen addresses can restart Syncthing during initialization.
      serviceConfig.Restart = "on-failure";
      serviceConfig.RestartSec = 1;
    };
    systemd.services.syncthing = lib.mkIf ready {
      serviceConfig = {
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
