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
    ../../profiles/daily.nix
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
    services.ssh.enable = true;
    virtual = {
      container.enable = true;
      kvm.enable = true;
    };
  };

  desktop.editor.vscodium.enable = true;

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
          auto = true;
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
      wine.enable = false;
      hmcl.enable = true;
      steam.enable = true;
    };
  };
}
