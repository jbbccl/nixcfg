{...}: {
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

  programs.git.config.user = {
    name = "jbbccl";
    email = "184189677+jbbccl@users.noreply.github.com";
  };

  programs.virt-manager.enable = true;

  features = {
    # 虚拟化
    kvm.enable = true;
    waydroid.enable = true;
    i915-sriov.enable = true;

    # 本地集群
    k3s.enable = true;
    kind.enable = true;

    safeeyes.enable = true;

    # AI 工具
    antigravity.enable = true;
    codex.enable = true;
    dsh.enable = true;

    # 网络与远程访问
    mihomo = {
      dnsMode = "redir-host";
      multiInterface = true;
      extraDirectCidrs = ["210.34.84.127/32"];
    };
    ssh.enable = true;
    vnc.enable = true;
    moonlight.enable = true;
    easytier = {
      enable = true;
      ipv4 = "10.144.144.2/24";
      peers = ["wss://app.bigdogbarks.top"];
      peerSecrets = ["peer_pc"];
      relayTunnel = "lap-tunnel";
    };

    # 安全测试
    pentest-packages.enable = true;
    wireshark.enable = true;
    yakit = {
      enable = true;
      chromePath = "/run/current-system/sw/bin/brave-origin";
    };

    # 游戏
    wine.enable = true;
    hmcl.enable = true;
    ludusavi.enable = true;
  };
}
