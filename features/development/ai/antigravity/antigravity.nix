{
  config,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.antigravity;

  # sbox mounts /nix/store (via --add-dir) but not /run/current-system or /etc/profiles,
  # so resolve NixOS profile symlinks in PATH/NIX_LD/SHELL to real store paths before launch.
  agyWrapped =
    (pkgs.writeShellScriptBin "agy" ''
      readlink_bin="${pkgs.coreutils}/bin/readlink"

      resolve_list() {
        local out="" p real_p
        local IFS=:
        set -f
        for p in $1; do
          case "$p" in
            /run/current-system/*|/etc/profiles/*|/nix/var/nix/profiles/*)
              real_p=$("$readlink_bin" -f "$p" 2>/dev/null || true)
              [ -n "$real_p" ] && p="$real_p"
              ;;
          esac
          out="''${out:+$out:}$p"
        done
        set +f
        printf '%s' "$out"
      }

      export PATH="$(resolve_list "''${PATH:-}")"
      [ -n "''${NIX_LD:-}" ] && export NIX_LD="$("$readlink_bin" -f "$NIX_LD" 2>/dev/null || printf '%s' "$NIX_LD")"
      [ -n "''${NIX_LD_LIBRARY_PATH:-}" ] && export NIX_LD_LIBRARY_PATH="$(resolve_list "$NIX_LD_LIBRARY_PATH")"
      [ -n "''${SHELL:-}" ] && export SHELL="$("$readlink_bin" -f "$SHELL" 2>/dev/null || printf '%s' "$SHELL")"

      exec ${pkgs.antigravity-cli}/bin/agy --add-dir /nix/store "$@"
    '')
    // {
      inherit (pkgs.antigravity-cli) meta version;
    };
in {
  options.features.antigravity.enable = lib.mkEnableOption "Antigravity IDE and CLI";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.sync) {
      sync.shares = {
        agy = {
          path = lib.mkDefault ".gemini/antigravity-cli/conversations";
          ignorePatterns = lib.mkDefault ["*.lock" "*.tmp" "*-shm"];
        };
        agy-annotations = {
          path = lib.mkDefault ".gemini/antigravity-cli/annotations";
          ignorePatterns = lib.mkDefault ["*.lock" "*.tmp"];
        };
      };
    };

    security.allowUserNamespaces = true;
    home-manager.users.${username}.home.packages = [
      agyWrapped
    ];
  };
}
