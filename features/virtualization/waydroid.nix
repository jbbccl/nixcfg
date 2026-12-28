{
  config,
  lib,
  ...
}: let
  cfg = config.features.waydroid;
in {
  options.features.waydroid.enable = lib.mkEnableOption "waydroid (Android container)";

  config = lib.mkIf cfg.enable {
    virtualisation.waydroid.enable = true;

    systemd.services.waydroid-container.wantedBy = lib.mkForce [];

    networking.firewall = {
      trustedInterfaces = ["waydroid0"];
      extraForwardRules = ''
        iifname "waydroid0" accept
      '';
    };
  };
}
