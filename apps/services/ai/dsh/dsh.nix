{
  config,
  lib,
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
    home-manager.users.${username}.home.packages = [pkg];
  };
}
