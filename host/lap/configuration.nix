# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../../profiles/daily.nix
    ../../profiles/d.nix
    ../../profiles/o.nix
    ../../profiles/s.nix
  ];

  services.logind.settings.Login = {
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "suspend";
    HandleLidSwitchDocked = "suspend";
    HoldoffTimeoutSec = "5s";
  };

  core.host = {
    scale = 1.5;
    monitors."eDP-1" = {
      mode = "3414x2134@60.0";
      scale = 1.5;
      position = {
        x = 1280;
        y = 0;
      };
    };
  };

  apps.toolkits.safeeyes.enable = true;
  apps.services = {
    k8s = {
      k3s.enable = true;
      kind.enable = true;
    };
    remote.private = {
      vnc.enable = true;
      streaming.enable = true;
      streaming.moonlight = true;
      easytier = {
        enable = true;
        ipv4 = "10.144.144.2/24";
        peers = ["wss://app.bigdogbarks.top"];
      };
    };
  };

    apps.game = {
    hmcl.enable = true;
    # linuwowo.enable = true;
    # gamepad.enable = true;
    # steam.enable = true;
  };
  
}
