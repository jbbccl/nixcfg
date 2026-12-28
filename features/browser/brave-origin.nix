{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.features.brave-origin;
in {
  options.features.brave-origin.enable = lib.mkEnableOption "brave origin browser";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.wm.browser) {
      wm.browser = lib.mkDefault ["brave-origin"];
    };

    environment.systemPackages = [pkgs.brave-origin];
  };
}
