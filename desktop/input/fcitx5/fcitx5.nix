{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.input.fcitx5;
  rimePath = config.desktop.input.rime.shareDir;

  # CapsLock 不应作为修饰键传给 librime，否则大写锁定时 BackSpace/Enter/方向键等失效
  fcitx5RimePatched = pkgs.fcitx5-rime.overrideAttrs (old: {
    postPatch =
      (old.postPatch or "")
      + ''
        substituteInPlace src/rimestate.cpp \
          --replace-fail \
          'KeyStates{KeyState::Mod1, KeyState::CapsLock, KeyState::Shift,' \
          'KeyStates{KeyState::Mod1, KeyState::Shift,'
      '';
  });
in {
  options.desktop.input.fcitx5.enable = lib.mkEnableOption "fcitx5 input method";

  config = lib.mkIf cfg.enable {
    desktop.input.rime.enable = lib.mkDefault true;

    home-manager.users.${username} = {config, ...}: {
      xdg.dataFile."fcitx5/rime" = {
        force = true;
        source = config.lib.file.mkOutOfStoreSymlink rimePath;
      };
      xdg.configFile."fcitx5/" = {
        force = true;
        recursive = true;
        source = ./config;
      };
      xdg.dataFile."fcitx5/themes/custom" = {
        force = true;
        recursive = true;
        source = ./plasma-theme;
      };
    };

    i18n.inputMethod = {
      type = "fcitx5";
      enable = true;
      fcitx5 = {
        waylandFrontend = true;
        addons = [
          fcitx5RimePatched
          pkgs.librime-lua
        ];
      };
    };
  };
}
