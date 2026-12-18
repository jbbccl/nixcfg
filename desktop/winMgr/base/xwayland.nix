{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.winMgr.base.xwayland;
  base = config.desktop.base;
  dpi = builtins.floor (96.0 * cfg.scale + 0.5);
in {
  options.desktop.winMgr.base.xwayland = {
    enable = lib.mkEnableOption "XWayland (xwayland-satellite, xsettingsd, Xresources)";
    scale = lib.mkOption {
      type = lib.types.number;
      default = 1;
    };
  };

  config = lib.mkIf cfg.enable {
    environment.sessionVariables.XAUTHORITY = "$HOME/.Xauthority";

    environment.systemPackages = with pkgs; [
      xauth
      xwayland-satellite
    ];

    home-manager.users.${username} = {
      services.xsettingsd = {
        enable = true;
        settings = {
          "Net/ThemeName" = config.desktop.base.gtk.themeName;
          "Net/IconThemeName" = base.iconThemeName;
          "Gtk/CursorThemeName" = base.cursorName;
          "Gtk/CursorThemeSize" = base.cursorSize;
          "Xft/DPI" = dpi * 1024;
          "Xft/Antialias" = 1;
          "Xft/Hinting" = 1;
          "Xft/HintStyle" = "hintslight";
          "Xft/RGBA" = "rgb";
        };
      };

      systemd.user.services.xsettingsd.Unit = {
        ConditionEnvironment = "DISPLAY";
        After = lib.mkForce ["graphical-session.target"];
      };

      xresources.properties = {
        "Xft.dpi" = dpi;
        "Xft.antialias" = 1;
        "Xft.hinting" = 1;
        "Xft.hintstyle" = "hintslight";
        "Xft.rgba" = "rgb";
      };

      systemd.user.services.xauth = {
        Unit = {
          Description = "Ensure Xauthority cookie exists for XWayland";
          ConditionEnvironment = "DISPLAY";
          PartOf = ["graphical-session.target"];
          After = ["graphical-session.target"];
        };
        Service = {
          Type = "oneshot";
          Environment = ["XAUTHORITY=%h/.Xauthority"];
          ExecStart = "${pkgs.writeShellScript "xauth-init" ''
            umask 077
            touch "$XAUTHORITY"
            ${pkgs.xauth}/bin/xauth -f "$XAUTHORITY" add "$DISPLAY" . "$(${pkgs.util-linux}/bin/mcookie)"
          ''}";
        };
        Install.WantedBy = ["graphical-session.target"];
      };

      systemd.user.services.xrdb = {
        Unit = {
          Description = "Load Xresources into XWayland";
          ConditionEnvironment = "DISPLAY";
          PartOf = ["graphical-session.target"];
          After = ["graphical-session.target"];
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.xrdb}/bin/xrdb -merge %h/.Xresources";
        };
        Install.WantedBy = ["graphical-session.target"];
      };
    };
  };
}
