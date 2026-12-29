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
    if hasCert
    then builtins.match "# ([A-Z2-7]{7}(-[A-Z2-7]{7}){7})\n-----BEGIN CERTIFICATE-----\n.*" (builtins.readFile cfg.certFile)
    else null;
  deviceId = if parsedId != null then builtins.head parsedId else null;
  safePath = p:
    !(lib.hasPrefix "/" p)
    && !(lib.hasSuffix "/" p)
    && lib.all (part: part != "" && part != "." && part != "..") (lib.splitString "/" p);
  peers = s: lib.filter (name: name != hostName && cfg.peers ? ${name}) (lib.unique s.hosts);
  shared = lib.filterAttrs (_: s:
    lib.elem hostName s.hosts && peers s != []
  ) cfg.shares;
  ready = hasCert && hasKey && deviceId != null && shared != {};
  devices = lib.getAttrs (lib.unique (lib.concatMap peers (builtins.attrValues shared))) cfg.peers;
  certStorePath =
    if builtins.hasContext cfg.certFile
    then cfg.certFile
    else toString (/. + cfg.certFile);
  easync = pkgs.writeShellApplication {
    name = "easync";
    runtimeInputs = with pkgs; [coreutils curl gnused jq easytier];
    text = builtins.readFile ./easync.sh;
  };
in {
  options.features.sync = {
    enable = lib.mkEnableOption "EasyTier 私网下通过 Syncthing 同步目录";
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
          path = lib.mkOption {
            type = lib.types.nonEmptyStr;
          };
          hosts = lib.mkOption {
            type = lib.types.listOf lib.types.nonEmptyStr;
            default = [];
          };
          ignorePatterns = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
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
        assertion = lib.all (s: safePath s.path) (builtins.attrValues cfg.shares);
        message = "Sync share path must be a safe home-relative path";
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
        folders = lib.mapAttrs (_: r: {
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
        }) shared;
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
