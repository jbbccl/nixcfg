{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.toolkits.localsend;
in {
  options.apps.toolkits.localsend.enable = lib.mkEnableOption "LocalSend LAN file sharing";

  config = lib.mkIf cfg.enable {
    networking.firewall = {
      allowedTCPPorts = [53317];
      allowedUDPPorts = [53317];
    };

    home-manager.users.${username}.home.packages = [pkgs.localsend];
  };
}
