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
  identity = "${config.secrets.path}/syncthing-${hostName}";
  cert = "${identity}.crt";
  key = "${identity}.key";
  hasCert = builtins.pathExists cert;
  hasKey = builtins.pathExists key;
  deviceId = if hasCert && hasKey then import ./device-id.nix lib cert else null;
  working = lib.filterAttrs (_: s: lib.elem hostName s.hosts && s.path != null) cfg.shares;
  peers = s: lib.filter (name: name != hostName && cfg.peers ? ${name}) (lib.unique (s.hosts ++ s.storeOnly));
  shared = lib.filterAttrs (id: s:
    (working ? ${id} || lib.elem hostName s.storeOnly) && peers s != []
  ) cfg.shares;
  ready = cfg.deviceId != null && shared != {};
  devices = lib.getAttrs (lib.concatMap peers (builtins.attrValues shared)) cfg.peers;
  cliConfig = pkgs.writeText "syncctl.json" (builtins.toJSON {
    host = hostName;
    resources = lib.mapAttrs (_: s: {inherit (s) type path;}) working;
  });
  syncctl = pkgs.writeShellScriptBin "syncctl" ''
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.fzf]}
    exec ${pkgs.python3}/bin/python3 ${./syncctl.py} ${cliConfig} "$@"
  '';
  hostList = lib.mkOption {
    type = lib.types.listOf lib.types.nonEmptyStr;
    default = [];
  };
in {
  options.features.sync = {
    enable = lib.mkEnableOption "虚拟局域网下通过 Syncthing 同步(依赖easytire)";
    deviceId = lib.mkOption {
      internal = true;
      type = lib.types.nullOr lib.types.nonEmptyStr;
      default = deviceId;
    };
    shares = lib.mkOption {
      default = {};
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          type = lib.mkOption {
            type = lib.types.nullOr (lib.types.enum ["snapshot" "collection"]);
            default = null;
          };
          path = lib.mkOption {
            type = lib.types.nullOr lib.types.nonEmptyStr;
            default = null;
          };
          hosts = hostList;
          storeOnly = hostList;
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
    home-manager.users.${username}.home.packages = lib.mkIf (working != {}) [syncctl];
    assertions = [
      {
        assertion = hasCert == hasKey && cfg.deviceId == deviceId;
        message = "Syncthing identity for ${hostName} must come from a matching .crt and .key pair.";
      }
      {
        assertion = lib.all (id: builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]*" id != null) (builtins.attrNames cfg.shares);
        message = "Invalid sync share ID";
      }
      {
        assertion = lib.all (s: (s.path == null) == (s.type == null)) (builtins.attrValues cfg.shares);
        message = "A sync share must declare type and path together";
      }
      {
        assertion = lib.all (s: lib.intersectLists s.hosts s.storeOnly == []) (builtins.attrValues cfg.shares);
        message = "A sync resource cannot list the same host in hosts and storeOnly";
      }
    ];

    sops.secrets.syncthing-key = lib.mkIf ready {
      sopsFile = key;
      format = "binary";
      key = "";
      restartUnits = ["syncthing.service"];
    };
    services.syncthing = lib.mkIf ready {
      enable = true;
      cert = toString (pkgs.runCommand "syncthing-${hostName}.pem" {} ''
        ${lib.getExe pkgs.openssl} x509 -inform DER -in ${lib.escapeShellArg cert} -out "$out"
      '');
      key = config.sops.secrets.syncthing-key.path;
      user = username;
      group = user.group;
      dataDir = user.home;
      configDir = "${user.home}/.local/state/syncctl/syncthing";
      settings = {
        devices = lib.mapAttrs (_: d: {
          inherit (d) id;
          addresses = ["tcp://${d.address}:22000"];
        }) devices;
        folders = lib.mapAttrs (id: r: {
          id = "syncctl-${id}";
          type = if working ? ${id} then "sendreceive" else "receiveonly";
          path = "${user.home}/.local/share/syncctl/${id}";
          devices = peers r;
        }) shared;
        options = {
          listenAddresses = ["tcp://0.0.0.0:22000"];
          globalAnnounceEnabled = false;
          localAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
        };
      };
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
