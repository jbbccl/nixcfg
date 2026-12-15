{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.apps.game.hmcl;
in {
  options.apps.game.hmcl.enable = lib.mkEnableOption "HMCL (Minecraft launcher)";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.hmcl];
  };
}
