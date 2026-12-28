{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.features.brave;
in {
  options.features.brave.enable = lib.mkEnableOption "brave browser";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.wm.browser) {
      wm.browser = lib.mkDefault ["brave-origin"];
    };

    environment.systemPackages = [pkgs.brave-origin];
  };
}
