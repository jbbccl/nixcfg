{
  config,
  lib,
  ...
}: let
  cfg = config.features.portable;
in {
  options.features.portable.enable = lib.mkEnableOption "Flatpak & AppImage support";

  config = lib.mkIf cfg.enable {
    services.flatpak.enable = true;
    programs.appimage = {
      enable = true;
      binfmt = true;
    };
  };
}
