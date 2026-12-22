{
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../../profiles/daily.nix
    ../../profiles/d.nix
    # ../../profiles/o.nix
    ../../profiles/s.nix
  ];

  services.upower.enable = lib.mkForce false;
 
  apps.services = {
    # k8s = {
    #   k3s.enable = true;
    #   prometheus.enable = true;
    # };
    remote.private = {
      vnc.enable = true;
      # vnc.auto = true;
      streaming.enable = true;
      streaming.moonlight = true;
      streaming.sunshine  = true;
      easytier ={
        enable = true;
        ipv4 = "10.144.144.1/24";
        relayDomain = "app.bigdogbarks.top";
      };
    };
  };
  apps.game = {
    hmcl.enable = true;
    linuwowo.enable = true;
    gamepad.enable = true;
    steam.enable = true;
  };

  core.host.monitors."DP-1" = {mode = "1920x1080@120.000";};
}
