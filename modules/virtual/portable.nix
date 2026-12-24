{
  config,
  lib,
  ...
}: let
  cfg = config.modules.virtual.portable;
in {
  options.modules.virtual.portable.enable = lib.mkEnableOption "Flatpak & AppImage support";

  config = lib.mkIf cfg.enable {
    services.flatpak.enable = true;
    programs.appimage = {
      enable = true;
      binfmt = true;
    };
  };
}
