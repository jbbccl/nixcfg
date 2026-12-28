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

  features = {
    niri.mouseAccelSpeed = -0.2;

    # AI 工具
    antigravity.enable = true;
    codex.enable = true;
    dsh.enable = true;

    # 网络与远程访问
    ssh.enable = true;
    vnc.enable = true;
    moonlight.enable = true;
    easytier = {
      enable = true;
      ipv4 = "10.144.144.3/24";
      peers = ["wss://app.bigdogbarks.top"];
    };

    # 游戏
    hmcl.enable = true;
    steam.enable = true;
  };
}
