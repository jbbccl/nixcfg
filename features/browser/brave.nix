{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.brave;
in {
  options.features.brave.enable = lib.mkEnableOption "brave browser";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.brave-origin];
  };
}
