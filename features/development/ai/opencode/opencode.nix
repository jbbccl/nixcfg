{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.opencode;
  opencodeWrapped = import ../wrap.nix {inherit config pkgs;} "opencode" pkgs.opencode "opencode";
in {
  options.features.opencode.enable = lib.mkEnableOption "opencode CLI";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      opencodeWrapped
    ];

    home-manager.users.${username} = {
      xdg.configFile."opencode/opencode.json" = {
        source = ./opencode.json;
      };
    };
  };
}
