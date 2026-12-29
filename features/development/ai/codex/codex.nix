{
  config,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.codex;
  codexWrapped = import ../wrap.nix {inherit config pkgs;} "codex" pkgs.codex "codex";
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
