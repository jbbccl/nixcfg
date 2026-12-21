{
  config,
  lib,
  ...
}: let
  desktopFile = {
    brave = "brave-origin.desktop";
  };
  selected = desktopFile.${config.desktop.browser.default};
in {
  options.desktop.browser.default = lib.mkOption {
    type = lib.types.enum ["brave"];
    default = "brave";
    description = "默认浏览器 (决定 mime handler, 需确保对应 browser.enable 已开)";
  };

  imports = [
    ./brave.nix
  ];

  config = lib.mkIf (config.desktop.browser.${config.desktop.browser.default}.enable or false) {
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
