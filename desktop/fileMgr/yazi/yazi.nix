{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.fileMgr.yazi;
in {
  options.desktop.fileMgr.yazi.enable = lib.mkEnableOption "yazi terminal file manager";

  config = lib.mkIf cfg.enable {
    services.udisks2.enable = true;

    environment.systemPackages = [
      (pkgs.yazi.override {_7zz = pkgs._7zz-rar;})
    ];

    programs.fish.shellInit = ''
      function y
        set tmp (mktemp -t "yazi-cwd.XXXXXX")
        command yazi $argv --cwd-file="$tmp"
        if read -z cwd < "$tmp"; and [ "$cwd" != "$PWD" ]; and test -d "$cwd"
          builtin cd -- "$cwd"
        end
        rm -f -- "$tmp"
      end
    '';

    programs.zsh.shellInit = ''
      function y() {
        local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
        yazi "$@" --cwd-file="$tmp"
        if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
          builtin cd -- "$cwd"
        fi
        rm -f -- "$tmp"
      }
    '';

    home-manager.users.${username} = {
      # 给 Yazi 的 `Z` 目录跳转提供真实历史记录
      programs.zoxide = {
        enable = true;
        enableFishIntegration = true;
        enableZshIntegration = true;
      };

      xdg.configFile = {
        "yazi/" = {
          force = true;
          recursive = true;
          source = ./config;
        };
        "yazi/plugins/mount.yazi".source = pkgs.yaziPlugins.mount;
        "yazi/plugins/smart-enter.yazi".source = pkgs.yaziPlugins.smart-enter;
        "yazi/plugins/toggle-pane.yazi".source = pkgs.yaziPlugins.toggle-pane;
      };
    };
  };
}
