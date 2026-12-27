{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.winMgr.niri;
  fileManager = lib.concatMapStringsSep " " builtins.toJSON (import ../file-manager.nix config.desktop);
  mkKdlBlocks = name: mkLines: attrs:
    builtins.concatStringsSep "\n" (
      lib.mapAttrsToList (
        key: val: let
          body = builtins.concatStringsSep "\n" (mkLines key val);
        in
          if body == ""
          then ""
          else "${name} \"${key}\" {\n${body}\n}\n"
      )
      attrs
    );
  mkNiriOutputKdl = mkKdlBlocks "output" (
    _: out:
      lib.optional out.off "    off"
      ++ lib.optional (out.mode != null) "    mode \"${out.mode}\""
      ++ lib.optional (out.scale != null) "    scale ${builtins.toString out.scale}"
      ++ lib.optional (out.transform != "normal") "    transform \"${out.transform}\""
      ++ lib.optional (out.position != null) "    position x=${builtins.toString out.position.x} y=${builtins.toString out.position.y}"
  );
  opt = t: d:
    lib.mkOption {
      type = t;
      default = d;
    };
in {
  options.desktop.winMgr.niri.enable = lib.mkEnableOption "niri window manager";
  options.desktop.winMgr.niri.mouseAccelSpeed = opt (lib.types.nullOr (lib.types.numbers.between (-1) 1)) null;

  config = lib.mkIf cfg.enable {
    programs.niri.enable = true;

    home-manager.users.${username}.xdg.configFile = {
      "niri/" = {
        force = true;
        recursive = true;
        source = ./config;
      };
      "niri/apps.kdl" = {
        force = true;
        text =
          lib.optionalString (config.desktop.shell.wall.waypaper.enable or false) ''
            spawn-at-startup "waypaper" "--restore"
          ''
          + lib.optionalString (fileManager != "") ''
            binds { Mod+E hotkey-overlay-title="Open explore" { spawn ${fileManager}; }; }
          '';
      };
      "niri/output.kdl" = {
        text = mkNiriOutputKdl config.core.host.monitors;
        force = true;
      };
      "niri/input.kdl" = {
        text = lib.optionalString (cfg.mouseAccelSpeed != null) ''
          input {
              mouse {
                  accel-speed ${builtins.toString cfg.mouseAccelSpeed}
              }
          }
        '';
        force = true;
      };
    };

    xdg.portal = {
      extraPortals = with pkgs; [xdg-desktop-portal-gnome];
      config.niri = {
        default = lib.mkForce ["gnome"];
        "org.freedesktop.impl.portal.FileChooser" = "gnome";
        "org.freedesktop.impl.portal.AppChooser" = "gnome";
      };
    };

    programs.uwsm = {
      waylandCompositors = {
        niri = {
          prettyName = "Niri";
          comment = "Niri compositor managed by UWSM";
          binPath = "${lib.getExe pkgs.niri}";
          extraArgs = ["--session"];
        };
      };
    };
  };
}
