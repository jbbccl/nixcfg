{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.labwc;
  appBinds = lib.concatStringsSep "\n    " (lib.concatMap (b:
    lib.optional (b.cmd != []) ''<keybind key="${b.key}"><action name="Execute" command="${lib.concatStringsSep " " b.cmd}"/></keybind>''
  ) [
    { key = "W-t"; cmd = config.features.wm.terminal; }
    { key = "W-b"; cmd = config.features.wm.browser; }
    { key = "W-e"; cmd = config.features.wm.fileManager; }
  ]);
  outputs = config.core.host.monitors;

  wlrRandrArgs = lib.concatStringsSep " " (
    lib.mapAttrsToList (
      name: out:
        lib.concatStringsSep " " (
          ["--output" (lib.escapeShellArg name)]
          ++ (
            if out.off
            then ["--off"]
            else
              lib.optionals (out.mode != null) ["--mode" (lib.escapeShellArg out.mode)]
              ++ lib.optionals (out.scale != null) ["--scale" (toString out.scale)]
              ++ lib.optionals (out.transform != "normal") ["--transform" (lib.escapeShellArg out.transform)]
              ++ lib.optionals (out.position != null) ["--pos" "${toString out.position.x},${toString out.position.y}"]
          )
        )
    )
    outputs
  );

  autostartText =
    lib.optionalString (wlrRandrArgs != "") ''
      ${lib.getExe pkgs.wlr-randr} ${wlrRandrArgs} || true
    ''
    + lib.optionalString (config.features.noctalia.enable or false) ''
      noctalia >/dev/null 2>&1 &
    ''
    + lib.optionalString (config.features.waypaper.enable or false) ''
      waypaper --restore >/dev/null 2>&1 &
    '';
in {
  options.features.labwc.enable = lib.mkEnableOption "labwc window manager";

  config = lib.mkIf cfg.enable {
    programs.labwc.enable = true;

    environment.systemPackages = [pkgs.wlr-randr];

    home-manager.users.${username} = {
      dconf.settings."org/gnome/desktop/wm/preferences".button-layout = "appmenu:minimize,maximize,close";

      xdg.configFile = {
        "labwc/rc.xml" = {
          force = true;
          text = builtins.replaceStrings ["<!-- @appBindings@ -->"] [appBinds] (builtins.readFile ./config/rc.xml);
        };
        "labwc/autostart" = {
          force = true;
          executable = true;
          text = autostartText;
        };
      };

      home.file.".local/share/themes/catppuccin-macchiato" = {
        force = true;
        recursive = true;
        source = ./themes/catppuccin-macchiato;
      };
    };

    xdg.portal = {
      extraPortals = with pkgs; [xdg-desktop-portal-wlr xdg-desktop-portal-gtk];
      config.labwc = {
        default = ["wlr" "gtk"];
        "org.freedesktop.impl.portal.Screenshot" = "wlr";
        "org.freedesktop.impl.portal.ScreenCast" = "wlr";
        "org.freedesktop.impl.portal.FileChooser" = "gtk";
        "org.freedesktop.impl.portal.AppChooser" = "gtk";
        "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
      };
    };

    programs.uwsm.waylandCompositors.labwc = {
      prettyName = "Labwc";
      comment = "Labwc compositor managed by UWSM";
      binPath = "${lib.getExe pkgs.labwc}";
    };
  };
}
