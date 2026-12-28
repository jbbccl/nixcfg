{
  config,
  lib,
  ...
}: {
  options.features.xkb.enable = lib.mkEnableOption "xkb keymap (us + caps:escape)";

  config = lib.mkIf config.features.xkb.enable {
    services.xserver.xkb = {
      layout = "us";
      options = lib.mkDefault "caps:escape";
    };
  };
}
