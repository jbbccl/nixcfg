{
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../private-ports.nix
    ../../profile/lite.nix
    ../../profile/daily.nix
    ../../profile/dev.nix
  ];

  services.logind.settings.Login = {
    HandleLidSwitch = "suspend";
    HandleLidSwitchExternalPower = "lock";
  };

  services.xserver.xkb.options = "";

  core.user.username = "hjl";

  modules.services.ssh.enable = true;

  desktop.winMgr.niri.mouseAccelSpeed = -0.2;

  apps = {
    services = {
      ai = {
        antigravity.enable = true;
        codex.enable = true;
        dsh.enable = true;
      };
      remote.private = {
        vnc.enable = true;
        streaming.moonlight = true;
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
