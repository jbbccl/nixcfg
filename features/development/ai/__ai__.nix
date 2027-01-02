{
  lib,
  config,
  pkgs,
  username,
  ...
}: let
  cfg = config.features;
  skills = import ./skills.nix {inherit lib pkgs;};
  anyCliAgent = cfg.opencode.enable || cfg.pi.enable || cfg.dsh.enable || cfg.codex.enable;
  apiKeysFile = config.secrets.path + "/api_keys.env";
  hasApiKeys = config.secrets.ignoreMissing || builtins.pathExists apiKeysFile;

  apiEnv = pkgs.writeShellScriptBin "apienv" ''
    set -euo pipefail
    ${lib.optionalString hasApiKeys ''
      if [ -r ${config.sops.secrets.api-key-env.path} ]; then
        set -a
        # shellcheck disable=SC1091
        source ${config.sops.secrets.api-key-env.path}
        set +a
      fi
    ''}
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

  options.features.apiKeyEnv.enable = lib.mkOption {
    type = lib.types.bool;
    default = anyCliAgent;
    defaultText = lib.literalExpression "anyCliAgent";
    description = "为启用的 AI CLI 提供 SOPS API 密钥和 apienv";
  };

  config = lib.mkMerge [
    (lib.mkIf (anyCliAgent && cfg.apiKeyEnv.enable) {
      warnings = lib.optional (!hasApiKeys) "features.apiKeyEnv: 缺少 ${apiKeysFile}，跳过 AI API 密钥";

      sops.secrets = lib.optionalAttrs hasApiKeys {
        api-key-env = {
          sopsFile = apiKeysFile;
          format = "dotenv";
          key = "";
          owner = username;
          group = "users";
          mode = "0400";
        };
      };

      environment.systemPackages = [apiEnv];
    })

    (lib.mkIf anyCliAgent {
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
