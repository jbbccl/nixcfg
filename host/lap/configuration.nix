# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).
{...}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
  ];

  services.logind.settings.Login = {
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "suspend";
    HandleLidSwitchDocked = "suspend";
    HoldoffTimeoutSec = "5s";
  };
  desktop.winMgr.base.xwayland.scale = 1.5;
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
}
