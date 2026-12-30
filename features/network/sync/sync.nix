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

  # 本机参与的共享与对端
  localShares = lib.filterAttrs (_: s: lib.elem hostName s.hosts) cfg.shares;
  sharePeers = s: lib.filter (n: n != hostName && cfg.peers ? ${n}) (lib.unique s.hosts);
  peers = lib.getAttrs (lib.unique (lib.concatMap sharePeers (builtins.attrValues localShares))) cfg.peers;
  ready = localShares != {};
  hasPeers = ready && peers != {};
  etDevice = config.services.easytier.instances.default.extraSettings.flags.dev_name or "";

  # 路径安全与冲突校验
  folderId = id: s: if s.mode == "zstd" then "easync-${id}" else id;
  safePath = p: p != null && lib.all (x: !lib.elem x ["" "." ".."]) (lib.splitString "/" p);
  reserved = [".local/share/easync" ".local/state/easync" ".local/state/syncthing"];
  allPaths = reserved ++ lib.filter (p: p != null) (lib.mapAttrsToList (_: s: s.path) localShares);
  noOverlap =
    lib.lists.allUnique allPaths
    && !(lib.any (a: lib.any (b: lib.hasPrefix "${a}/" b) allPaths) allPaths);

  easyncConfig = pkgs.writeText "easync.json" (builtins.toJSON {
    inherit hostName peers;
    managed = builtins.attrNames cfg.shares;
    shares = lib.mapAttrs (_: s: {
      inherit (s) mode path ignorePatterns keep;
      hosts = sharePeers s;
    }) localShares;
  });
  easync = pkgs.writeShellScriptBin "eznc" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.easytier]}
    exec ${lib.getExe pkgs.python3} ${./easync.py} ${easyncConfig} "$@"
  '';
in {
  options.features.sync = {
    enable = lib.mkEnableOption "EasyTier 私网下通过 Syncthing 同步";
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
      type = lib.types.attrsOf lib.types.nonEmptyStr;
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = [easync];

    assertions = [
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

    # Syncthing 服务与私网隔离
    services.syncthing = lib.mkIf ready {
      enable = true;
      overrideDevices = false;
      overrideFolders = false;
      user = username;
      group = user.group;
      dataDir = user.home;
      configDir = "${user.home}/.local/state/syncthing";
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
      postStart = "${lib.getExe easync} _configure";
    };
    systemd.services.syncthing = lib.mkIf ready {
      serviceConfig = {
        UMask = "0077";
        IPAddressDeny = "any";
        IPAddressAllow = ["localhost"] ++ builtins.attrValues peers;
      };
    };
    systemd.services.syncthing-autopair = lib.mkIf hasPeers {
      description = "Syncthing EasyTier auto-pairing watcher";
      after =
        ["syncthing.service" "syncthing-init.service"]
        ++ lib.optional (options ? services.easytier) "easytier-default.service";
      bindsTo = ["syncthing.service"];
      wantedBy = ["syncthing.service"];
      restartTriggers = [easyncConfig];
      serviceConfig = {
        User = username;
        Group = user.group;
        UMask = "0077";
        ExecStart = "${lib.getExe easync} _watch";
        ExecReload = "${pkgs.coreutils}/bin/kill -USR1 $MAINPID";
        Restart = "on-failure";
        RestartSec = 2;
        IPAddressDeny = "any";
        IPAddressAllow = ["localhost"] ++ builtins.attrValues peers;
      };
    };
    systemd.services.syncthing-autopair-resume = lib.mkIf hasPeers {
      description = "Trigger Syncthing auto-pair check on resume";
      after = ["suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target"];
      wantedBy = ["suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "easync-autopair-resume" ''
          ${pkgs.systemd}/bin/systemctl reload --no-block syncthing-autopair.service 2>/dev/null || true
        '';
      };
    };
    networking.networkmanager.dispatcherScripts = lib.mkIf hasPeers [
      {
        source = pkgs.writeShellScript "easync-autopair-nm" ''
          if [ "$2" = "up" ] || [ "$2" = "connectivity-change" ]; then
            if [ "$1" != "lo" ] && [ "$1" != ${lib.escapeShellArg etDevice} ]; then
              ${pkgs.systemd}/bin/systemctl reload --no-block syncthing-autopair.service 2>/dev/null || true
            fi
          fi
        '';
      }
    ];
    features = lib.optionalAttrs (options ? features.easytier) {
      easytier.allowedTCPPorts = lib.optional ready 22000;
    };
  };
}
