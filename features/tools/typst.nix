{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.typst;
in {
  options.features.typst.enable = lib.mkEnableOption "Typst toolchain (typst + tinymist)";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = with pkgs; [
        typst
        tinymist
      ];
    };
  };
}
