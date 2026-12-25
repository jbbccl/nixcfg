{
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../../profile/lite.nix
    ../../profile/daily.nix
  ];

  services.upower.enable = lib.mkForce false;

  core.host.monitors."DP-1" = {mode = "1920x1080@120.000";};

  programs.git.config.user = {
    name = "jbbccl";
    email = "184189677+jbbccl@users.noreply.github.com";
  };

  modules = {
    lang.list = ["c-cpp" "javascript" "python" "rust" "go" "java"];
    services.ssh.enable = true;
    shells.zsh.enable = true;
    virtual = {
      container.enable = true;
      # kvm.enable = true;
      # waydroid.enable = true;
      # i915-sriov.enable = true;
    };
  };

  desktop = {
    # winMgr.niri.mouseAccelSpeed = -0.2;
    editor = {
      vscodium.enable = true;
      zed.enable = true;
    };
  };

  apps = {
    toolkits = {
      # safeeyes.enable = true;
      # vm-managers.enable = true;
    };

    services = {
      ai = {
        antigravity.enable = true;
        codex.enable = true;
        dsh.enable = true;
        # opencode.enable = true;
        # pi.enable = true;
      };
      k8s = {
        # k3s.enable = true;
        # kind.enable = true;
      };
      remote = {
        # cloudflared = {
        #   enable = true;
        #   ingress = {};
        # };
        private = {
          vnc = {
            enable = true;
            # auto = true;
          };
          streaming = {
            enable = true;
            moonlight = true;
            sunshine = true;
          };
          easytier = {
            enable = true;
            ipv4 = "10.144.144.1/24";
            peerSecrets = ["easytier_peer_lap"];
            relayTunnel = "sh-tunnel"; # 同步加密域名后改 "pc-tunnel"
          };
        };
      };
    };

    pentest = {
      # packages.enable = true;
      # wireshark.enable = true;
      # yakit = {
      #   enable = true;
      #   chromePath = "/run/current-system/sw/bin/brave-origin";
      # };
    };

    game = {
      wine.enable = true;
      hmcl.enable = true;
      steam.enable = true;
      linuwowo.enable = true;
      gamepad.enable = true;
    };
  };
}
