{
  config,
  lib,
  ...
}: let
  cfg = config.features.localsend;
in {
  options.features.localsend.enable = lib.mkEnableOption "LocalSend LAN file sharing";

  config = lib.mkIf cfg.enable {
    programs.localsend.enable = true;
  };
}
