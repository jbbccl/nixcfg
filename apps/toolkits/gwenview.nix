{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.toolkits.gwenview;
in {
  options.apps.toolkits.gwenview.enable = lib.mkEnableOption "Gwenview image viewer & annotator";

  config = lib.mkIf cfg.enable {
    xdg.mime.defaultApplications = lib.genAttrs [
      "image/png"
      "image/jpeg"
      "image/webp"
      "image/gif"
      "image/avif"
      "image/bmp"
      "image/svg+xml"
      "image/tiff"
    ] (_: "org.kde.gwenview.desktop");

    home-manager.users.${username}.home.packages = with pkgs.kdePackages; [
      gwenview
      kimageformats
    ];
  };
}
