{...}: {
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

  modules = {
    services.ssh.enable = true;
    virtual = {
      kvm.enable = true;
      waydroid.enable = true;
      i915-sriov.enable = true;
    };
  };

  programs.virt-manager.enable = true;

  apps = {
    toolkits.safeeyes.enable = true;

    services = {
      ai = {
        antigravity.enable = true;
        codex.enable = true;
        dsh.enable = true;
      };
      proxy.mihomo.dnsMode = "redir-host";
      k8s = {
        k3s.enable = true;
        kind.enable = true;
      };
      remote.private = {
        vnc.enable = true;
        streaming.moonlight = true;
        easytier = {
          enable = true;
          ipv4 = "10.144.144.2/24";
          peers = ["wss://app.bigdogbarks.top"];
          peerSecrets = ["peer_pc"];
          relayTunnel = "lap-tunnel";
        };
      };
    };

    pentest = {
      packages.enable = true;
      wireshark.enable = true;
      yakit = {
        enable = true;
        chromePath = "/run/current-system/sw/bin/brave-origin";
      };
    };

    game = {
      wine.enable = true;
      hmcl.enable = true;
    };
  };
}
