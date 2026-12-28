{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.xwayland;
  base = config.features.theme or {};
  dpi = builtins.floor (96.0 * config.core.host.scale + 0.5);
in {
  options.features.xwayland.enable =
    lib.mkEnableOption "XWayland (xwayland-satellite, xsettingsd, Xresources)";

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
          "Net/ThemeName" = config.features.gtk.themeName or "Adwaita";
          "Net/IconThemeName" = base.iconThemeName or "Adwaita";
          "Gtk/CursorThemeName" = base.cursorName or "Adwaita";
          "Gtk/CursorThemeSize" = base.cursorSize or 24;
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
