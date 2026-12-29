{
  config,
  lib,
  options,
  pkgs,
  username,
  inputs,
  ...
}: let
  cfg = config.features.dsh;
  # pkg = inputs.deepseek-harness.legacyPackages.${pkgs.stdenv.hostPlatform.system}.presets.tui;
  pkg = inputs.deepseek-harness.packages.${pkgs.stdenv.hostPlatform.system}.dsh;
in {
  options.features.dsh.enable = lib.mkEnableOption "dsh (DeepSeek Harness CLI)";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.sync) {
      sync.shares.dsh = {
        path = lib.mkDefault ".dsh/sessions";
        ignorePatterns = lib.mkDefault ["*.lock" "*.tmp"];
      };
    };

    nix.settings = {
      extra-substituters = [
        "https://deepseek-harness-nix.cachix.org"
      ];
      extra-trusted-public-keys = [
        "deepseek-harness-nix.cachix.org-1:5NrkwLN9veNMhiINtU5ZeV4isXFhFsOwn6Ms7J1M+TA="
      ];
    };

    home-manager.users.${username}.home.packages = [pkg];
  };
}
