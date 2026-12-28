{
  config,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.yazi;
in {
  options.features.yazi.enable = lib.mkEnableOption "yazi terminal file manager";

  config = lib.mkIf cfg.enable {
    # 优先级介于 GUI 文件管理器 (1000) 与选项空默认值 (1500) 之间
    features = lib.optionalAttrs (options ? features.wm.fileManager) {
      wm.fileManager = lib.mkIf config.xdg.terminal-exec.enable (lib.mkOverride 1200 ["xdg-terminal-exec" "yazi"]);
    };

    services.gvfs.enable = true;
    programs.fuse.enable = true;

    environment.systemPackages = [
      (pkgs.yazi.override {_7zz = pkgs._7zz-rar;})
      pkgs.fuse-archive
      pkgs.ratarmount
      pkgs.glib.bin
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

    programs.zsh.interactiveShellInit = ''
      eval "$(${lib.getExe pkgs.zoxide} init zsh)"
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
      # 给 Yazi 的 `Z` 目录跳转提供真实历史记录 (zsh 侧由 programs.zsh.interactiveShellInit 初始化)
      programs.zoxide = {
        enable = true;
        enableFishIntegration = true;
      };

      xdg.configFile = {
        "yazi/" = {
          force = true;
          recursive = true;
          source = ./config;
        };
        "yazi/plugins/gvfs.yazi".source = pkgs.yaziPlugins.gvfs;
        "yazi/plugins/toggle-pane.yazi".source = pkgs.yaziPlugins.toggle-pane;
      };
    };
  };
}
