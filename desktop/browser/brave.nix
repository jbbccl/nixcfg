{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.desktop.browser.brave;
in {
  options.desktop.browser.brave.enable = lib.mkEnableOption "brave browser";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.brave-origin];
  };
}
