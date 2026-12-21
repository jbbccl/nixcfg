{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.game.gamepad;
  python = pkgs.python3.withPackages (ps: [ps.evdev]);
  configFile = pkgs.writeText "kbd-gamepad-config.json" (builtins.toJSON {
    keymap = cfg.keymap;
    toggle_key = cfg.toggleKey;
  });

  gamepadControls = [
    "ls_up"
    "ls_down"
    "ls_left"
    "ls_right"
    "l3"
    "rs_up"
    "rs_down"
    "rs_left"
    "rs_right"
    "r3"
    "dpad_up"
    "dpad_down"
    "dpad_left"
    "dpad_right"
    "a"
    "b"
    "x"
    "y"
    "lb"
    "rb"
    "lt"
    "rt"
    "start"
    "select"
    "guide"
  ];
in {
  options.apps.game.gamepad = {
    enable = lib.mkEnableOption "Virtual Xbox 360 gamepad mapped from a dedicated keyboard";

    device = lib.mkOption {
      type = lib.types.coercedTo lib.types.str lib.singleton (lib.types.nonEmptyListOf lib.types.str);
      default = [
        "/dev/input/by-id/usb-SEMICO_USB_Keyboard-event-kbd"
        "/dev/input/by-id/usb-SEMICO_USB_Keyboard-if01-event-kbd"
      ];
      description = "Stable evdev path(s) (/dev/input/by-id/... or /dev/input/by-path/...) of the keyboard to grab.";
    };

    autoStart = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Start kbd-gamepad automatically at boot.";
    };

    toggleKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "KEY_RIGHTCTRL";
      description = "Linux KEY_* name to toggle between gamepad and keyboard mode (null to disable).";
    };

    keymap = lib.mkOption {
      type = lib.types.attrsOf (lib.types.enum gamepadControls);
      default = {
        KEY_W = "ls_up";
        KEY_S = "ls_down";
        KEY_A = "ls_left";
        KEY_D = "ls_right";
        KEY_Q = "l3";
        KEY_UP = "rs_up";
        KEY_DOWN = "rs_down";
        KEY_LEFT = "rs_left";
        KEY_RIGHT = "rs_right";
        KEY_G = "r3";
        KEY_Z = "dpad_up";
        KEY_X = "dpad_down";
        KEY_C = "dpad_left";
        KEY_V = "dpad_right";
        KEY_J = "a";
        KEY_K = "b";
        KEY_U = "y";
        KEY_I = "x";
        KEY_Y = "lb";
        KEY_O = "rb";
        KEY_H = "lt";
        KEY_L = "rt";
        KEY_ESC = "start";
        KEY_B = "select";
        KEY_N = "guide";
      };
      description = "Mapping from Linux KEY_* names to virtual Xbox 360 gamepad controls.";
    };
  };

  config = lib.mkIf cfg.enable {
    hardware.uinput.enable = true;

    security.polkit.enable = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "kbd-gamepad.service" &&
            (action.lookup("verb") == "start" || action.lookup("verb") == "stop" || action.lookup("verb") == "restart") &&
            subject.user == "${username}") {
          return polkit.Result.YES;
        }
      });
    '';

    systemd.services.kbd-gamepad = {
      description = "Virtual Xbox 360 gamepad from dedicated keyboard";
      wantedBy = lib.optionals cfg.autoStart ["multi-user.target"];
      after = ["systemd-udevd.service"];
      serviceConfig = {
        ExecStart = "${python}/bin/python3 ${./gamepad.py} ${configFile} ${lib.escapeShellArgs cfg.device}";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
