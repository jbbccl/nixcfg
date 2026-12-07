{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.game.minecraft-server;

  levelName = "world";
  userHome = config.users.users.${username}.home;
  defaultDataDir = "/var/lib/minecraft";#"${userHome}/.mc-server";沙箱隔离home目录
  defaultSaveDir = "${userHome}/.minecraft/saves/server";

  authlibInjector = pkgs.fetchurl {
    url = "https://github.com/yushijinhun/authlib-injector/releases/download/v1.2.8/authlib-injector-1.2.8.jar";
    hash = "sha256-nH9DQ+bIIDSVj/tIwUossMhZKL5ygxA84X2gDG1aexA=";
  };
  # 预取 LittleSkin API 元数据，避免开机无网络时 authlib-injector 直接退出
  # 更新：curl -s https://littleskin.cn/api/yggdrasil | base64 -w0 > apps/game/littleskin-yggdrasil.b64
  authlibPrefetched = builtins.replaceStrings [ "\n" "\r" ] [ "" "" ] (builtins.readFile ./littleskin-yggdrasil.b64);

  # Fabric 服务端（支持 mods 目录）。升级游戏版本时同步改 loader/installer 并更新 hash：
  # curl -s https://meta.fabricmc.net/v2/versions/loader/${mcVersion} | head
  mcVersion = "26.3";
  fabricLoader = "0.20.1";
  fabricInstaller = "1.1.2";

  fabricServer = pkgs.stdenvNoCC.mkDerivation {
    pname = "fabric-minecraft-server";
    version = "${mcVersion}-${fabricLoader}";

    # 启动器首次运行会自行下载原版服务端和依赖库到 dataDir
    src = pkgs.fetchurl {
      url = "https://meta.fabricmc.net/v2/versions/loader/${mcVersion}/${fabricLoader}/${fabricInstaller}/server/jar";
      hash = "sha256-cERpR2VbT48oarqJaqTBmiVejKinMGNu8qYBeuRBXZU=";
    };

    nativeBuildInputs = [pkgs.makeWrapper];
    dontUnpack = true;

    installPhase = ''
      install -Dm644 $src $out/share/fabric/server.jar
      makeWrapper ${lib.getExe pkgs.openjdk25_headless} $out/bin/minecraft-server \
        --append-flags "-jar $out/share/fabric/server.jar nogui" \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pkgs.udev]}
    '';
  };

  # Distant Horizons 服务端：与客户端 ~/.minecraft/mods 的 3.4.0 同一文件（自带 Fabric API）
  distantHorizons = pkgs.fetchurl {
    url = "https://cdn.modrinth.com/data/uCdwusMi/versions/76CRwgQe/DistantHorizons-3.4.0-26.3-fabric-neoforge.jar";
    hash = "sha256-fabZ58GEe6wRPZzz+5SrvBlX/uA/iya3SlD2ZnvmRGI=";
  };
in {
  options.apps.game.minecraft-server = {
    enable = lib.mkEnableOption "Minecraft 服务端";
    ip = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "127.0.0.1";
    };
    saveDir = lib.mkOption {
      type = lib.types.str;
      default = defaultSaveDir;
      description = "停服后存档存放的目录，可直接设为单人游戏存档路径";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = defaultDataDir;
    };
  };

  config = lib.mkIf cfg.enable {
    services.minecraft-server = {
      enable = true;
      eula = true;
      declarative = true;
      openFirewall = true;
      dataDir = cfg.dataDir;
      package = fabricServer;

      jvmOpts = lib.concatStringsSep " " [
        "-Xms2G"
        "-Xmx4G"
        "-XX:+UseZGC"
        "-XX:+DisableExplicitGC"
        "-XX:+PerfDisableSharedMem"
        "-XX:+ExitOnOutOfMemoryError"
        "-javaagent:${authlibInjector}=https://littleskin.cn/api/yggdrasil"
        "-Dauthlibinjector.yggdrasil.prefetched=${authlibPrefetched}"
      ];

      serverProperties ={
          server-port = 25565;
          online-mode = true;
          difficulty = "hard"; # 难度还不能继承
          white-list = false;
          level-name = levelName;
          spawn-protection = 0;
          server-ip = cfg.ip;
        };
    };

    users.users.${username}.extraGroups = [ "minecraft" ];
    users.users.minecraft.homeMode = "2770";

    systemd.services.minecraft-server = {
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      serviceConfig = {
        UMask = lib.mkForce "0007";

        # 启动前：将单机存档移入服务端目录，并修正归属为 minecraft
        ExecStartPre = lib.mkBefore [
          "+${pkgs.writeShellScript "minecraft-world-prepare" ''
            set -euo pipefail

            # mods 目录：Fabric 从这里加载模组，组内可直接写入
            install -d -o minecraft -g minecraft -m 2770 "${cfg.dataDir}/mods"
            ln -sfn ${distantHorizons} "${cfg.dataDir}/mods/distant-horizons.jar"
            # -----

            SERVER_WORLD="${cfg.dataDir}/${levelName}"
            SINGLE_WORLD="${cfg.saveDir}"

            if [ -d "$SINGLE_WORLD" ] && [ -d "$SERVER_WORLD" ]; then
              echo "错误: 服务端世界 ($SERVER_WORLD) 与单机存档 ($SINGLE_WORLD) 同时存在，请人工检查避免覆盖" >&2
              exit 1
            fi

            if [ -d "$SINGLE_WORLD" ]; then
              mkdir -p "${cfg.dataDir}"
              mv -T "$SINGLE_WORLD" "$SERVER_WORLD"
              chown -R minecraft:minecraft "$SERVER_WORLD"
              chmod -R u+rwX,g+rwX "$SERVER_WORLD"
            fi

            # 仅当世界目录已存在时校验 level.dat，允许首次开服自动生成新世界
            if [ -d "$SERVER_WORLD" ] && [ ! -r "$SERVER_WORLD/level.dat" ]; then
              echo "错误: $SERVER_WORLD/level.dat 缺失或不可读，存档可能已损坏" >&2
              exit 1
            fi
          ''}"
        ];

        # 停服后：将世界移回单机存档目录，并把归属权还给当前用户
        ExecStopPost = lib.mkAfter [
          "+${pkgs.writeShellScript "minecraft-world-release" ''
            set -euo pipefail
            SERVER_WORLD="${cfg.dataDir}/${levelName}"
            SINGLE_WORLD="${cfg.saveDir}"

            if [ -d "$SERVER_WORLD" ] && [ ! -e "$SINGLE_WORLD" ]; then
              # 确保父目录存在且归属用户（防止首次开服自动生成的世界无处可放）
              mkdir -p "$(dirname "$SINGLE_WORLD")"
              chown ${username}:users "$(dirname "$SINGLE_WORLD")"

              mv -T "$SERVER_WORLD" "$SINGLE_WORLD"
              chown -R ${username}:users "$SINGLE_WORLD"
              chmod -R u+rwX,g+rwX "$SINGLE_WORLD"
            fi
          ''}"
        ];
      };
    };

    home-manager.users.${username} = { config, ... }: {
      home.file.".mc-server".source = config.lib.file.mkOutOfStoreSymlink cfg.dataDir;
    };
  };
}