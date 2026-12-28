{
  config,
  lib,
  ...
}: let
  desktopFile = {
    brave-origin = "brave-origin.desktop";
    brave = "brave-browser.desktop";
  };
  selected = desktopFile.${config.features.browser.default};
in {
  options.features.browser.default = lib.mkOption {
    type = lib.types.enum ["brave-origin" "brave"];
    default = "brave-origin";
    description = "默认浏览器，仅在对应浏览器启用时设置 MIME 关联";
  };

  imports = [
    ./brave-origin.nix
    ./brave.nix
  ];

  config = lib.mkIf (config.features.${config.features.browser.default}.enable or false) {
    xdg.mime.defaultApplications = {
      "text/html" = selected;
      "application/pdf" = selected;
      "x-scheme-handler/http" = selected;
      "x-scheme-handler/https" = selected;
      "x-scheme-handler/about" = selected;
      "x-scheme-handler/unknown" = selected;
    };
  };
}
