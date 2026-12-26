{
  lib,
  config,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.services.ai;
  skills = import ./skills.nix {inherit lib pkgs;};
  anyCliAgent = cfg.opencode.enable || cfg.pi.enable || cfg.dsh.enable || cfg.codex.enable;

  apiEnv = pkgs.writeShellScriptBin "apienv" ''
    set -euo pipefail
    if [ -r ${config.sops.secrets.api-key-env.path} ]; then
      set -a
      # shellcheck disable=SC1091
      source ${config.sops.secrets.api-key-env.path}
      set +a
    fi
    shell="''${SHELL:-${pkgs.fish}/bin/fish}"
    case "''${1:-}" in
      fish|zsh|bash)
        shell="$1"
        shift
        ;;
    esac
    case "$(basename "$shell")" in
      fish) exec ${pkgs.fish}/bin/fish -l "$@" ;;
      zsh)  exec ${pkgs.zsh}/bin/zsh -l "$@" ;;
      bash) exec ${pkgs.bashInteractive}/bin/bash -l "$@" ;;
      *)    exec "$shell" "$@" ;;
    esac
  '';
in {
  imports = [
    ./opencode/opencode.nix
    ./pi/pi.nix
    ./dsh/dsh.nix
    ./antigravity/antigravity.nix
    ./codex/codex.nix
  ];

  config = lib.mkMerge [
    (lib.mkIf anyCliAgent {
      sops.secrets.api-key-env = {
        sopsFile = config.secrets.path + "/api_keys.env";
        format = "dotenv";
        key = "";
        owner = username;
        group = "users";
        mode = "0400";
      };

      environment.systemPackages = [apiEnv];

      # codex / opencode / pi 均原生读取 ~/.agents/skills，避免多目录重复加载
      home-manager.users.${username}.home.file.".agents/skills" = {
        source = skills;
        recursive = true;
      };
    })

    (lib.mkIf cfg.antigravity.enable {
      home-manager.users.${username}.home.file.".gemini/config/skills" = {
        source = skills;
        recursive = true;
      };
    })
  ];
}
