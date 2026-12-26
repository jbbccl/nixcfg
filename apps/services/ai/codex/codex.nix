{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.services.ai.codex;
  codexWrapped = import ../wrap.nix {inherit config pkgs;} "codex" pkgs.codex "codex";
in {
  options.apps.services.ai.codex.enable = lib.mkEnableOption "OpenAI Codex CLI";

  config = lib.mkIf cfg.enable {
    security.allowUserNamespaces = true;

    environment.etc."codex/config.toml".text = ''
      model_context_window = 872000
    '';

    home-manager.users.${username}.home.packages = [
      codexWrapped
    ];
  };
}
