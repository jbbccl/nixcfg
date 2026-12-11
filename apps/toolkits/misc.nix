{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.apps.toolkits.misc;
  
  # 2026-12-07 localsend libz.so.1 not found
  localsend = pkgs.symlinkJoin {
    name = "localsend";
    paths = [pkgs.localsend];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      rm $out/bin/localsend_app
      makeWrapper ${pkgs.localsend}/app/localsend/localsend_app $out/bin/localsend_app \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pkgs.zlib]}
    '';
  };
in {
  options.apps.toolkits.misc.enable = lib.mkEnableOption "misc desktop apps";

  config = lib.mkIf cfg.enable {
    # locosend
    networking.firewall = {
      allowedTCPPorts = [53317];
      allowedUDPPorts = [53317];
    };

    home-manager.users.${username} = {
      home.packages = with pkgs; [
        # ── editor ────────────────────────────────────
        # zathura
        # gimp
        imhex
        # libreoffice-qt
        # kdePackages.calligra
        # onlyoffice-desktopeditors
        obsidian
        # ocamlPackages.cpdf
        # krita
        # blender
        # ── stream ────────────────────────────────────
        # 不要浏览器源, 省掉 cef (0.4G)
        (obs-studio.override {browserSupport = false;})
        # showmethekey
        vlc

        # ── apps ──────────────────────────────────────
        # bottles
        gearlever
        localsend
        # pomodoro-gtk
        # keepassxc
        qbittorrent-enhanced

        # ── 某些功能 ──────────────────────────────────
        btop
        kdePackages.filelight
        xfce4-taskmanager

        # ── xjb ───────────────────────────────────────
        # fastfetch
        jq
        openssl
        xeyes
        safeeyes

        # ── misc ───────────────────────────────────
        bubblewrap
        mariadb.client
      ];
      systemd.user.services.safeeyes = {
        Unit = {
          Description = "SafeEyes eye strain prevention";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          ExecStart = "${pkgs.safeeyes}/bin/safeeyes";
          Restart = "on-failure";
        };
        Install = {
          WantedBy = [ "graphical-session.target" ];
        };
      };
      
    };
  };
}
