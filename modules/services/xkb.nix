{
  config,
  lib,
  ...
}: {
  options.modules.services.xkb.enable = lib.mkEnableOption "xkb keymap (us + caps:escape)";

  config = lib.mkIf config.modules.services.xkb.enable {
    services.xserver.xkb = {
      layout = "us";
      options = lib.mkDefault "caps:escape";
    };
  };
}
