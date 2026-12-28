{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.hmcl;
in {
  options.features.hmcl.enable = lib.mkEnableOption "HMCL (Minecraft launcher)";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.hmcl];
  };
}
