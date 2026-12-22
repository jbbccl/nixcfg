{
  lib,
  self,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../desktop.nix
    ../daily.nix
  ];

  services.logind.settings.Login = {
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "lock";
  };

  services.xserver.xkb.options = lib.mkForce "";

  secrets.path = "${self}/secrets/hjl";
  core.user.username = "hjl";
  desktop.winMgr.niri.mouseAccelSpeed = -0.2;

  modules = {
    lang.list = ["c-cpp" "javascript" "python" "rust" "go" "java"];
    shells.zsh.enable = true;
    services.ssh.enable = true;
    virtual = {
      container.enable = true;
      kvm.enable = true;
    };
  };

  apps = {
    toolkits.vm-managers.enable = true;

    services = {
      ai = {
        opencode.enable = true;
        pi.enable = true;
      };
      remote.private = {
        vnc = {
          enable = true;
          auto = false;
        };
        streaming = {
          enable = true;
          moonlight = true;
        };
        easytier = {
          enable = true;
          ipv4 = "10.144.144.3/24";
          peers = ["wss://app.bigdogbarks.top"];
        };
      };
    };

    game = {
      hmcl.enable = true;
      steam.enable = true;
    };
  };
}
