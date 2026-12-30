{
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../sync.nix
    ../../profile/lite.nix
    ../../profile/daily.nix
    ../../profile/dev.nix
  ];

  services.upower.enable = lib.mkForce false;

  core.host.monitors."DP-1" = {mode = "1920x1080@120.000";};

  programs.git.config.user = {
    name = "jbbccl";
    email = "184189677+jbbccl@users.noreply.github.com";
  };

  features = {
    # 浏览器
    # brave.enable = true;

    # AI 工具
    antigravity.enable = true;
    codex.enable = true;
    dsh.enable = true;

    # 网络与远程访问
    mihomo.extraDirectCidrs = ["210.34.84.127/32"];
    ssh.enable = true;
    vnc.enable = true;
    moonlight.enable = true;
    sunshine.enable = true;
    sync.introducer = true;
    easytier = {
      enable = true;
      ipv4 = "10.144.144.1/24";
      peerSecrets = ["peer_lap"];
      relayTunnel = "sh-tunnel"; # 同步加密域名后改 "pc-tunnel"
    };

    # 游戏
    wine.enable = true;
    hmcl.enable = true;
    steam.enable = true;
    linuwowo.enable = true;
    gamepad = {
      enable = true;
      device = [
        "/dev/input/by-id/usb-SEMICO_USB_Keyboard-event-kbd"
        "/dev/input/by-id/usb-SEMICO_USB_Keyboard-if01-event-kbd"
      ];
    };
  };
}
