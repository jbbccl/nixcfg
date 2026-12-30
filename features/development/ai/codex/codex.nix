{
  config,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.codex;
  codexWrapped = import ../wrap.nix {
    inherit config pkgs;
    preRun = ''
      sessions="''${CODEX_HOME:-$HOME/.codex}/sessions"
      if [ -d "$sessions" ]; then
        ${pkgs.coreutils}/bin/timeout 10s ${lib.getExe pkgs.python3} ${./index_sessions.py} ${pkgs.codex}/bin/codex "$sessions" ||
          echo "Codex 会话索引补录失败，下次启动时重试" >&2
      fi
    '';
  } "codex" pkgs.codex "codex";
in {
  options.features.codex.enable = lib.mkEnableOption "OpenAI Codex CLI";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.sync) {
      sync.shares.codex = {
        path = lib.mkDefault ".codex/sessions";
        ignorePatterns = lib.mkDefault ["*.lock" "*.tmp"];
      };
    };

    security.allowUserNamespaces = true;

    environment.etc."codex/config.toml".text = ''
      model_context_window = 872000
    '';

    home-manager.users.${username}.home.packages = [
      codexWrapped
    ];
  };
}
