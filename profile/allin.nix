{lib, ...}: {
  modules = {
    lang.list = lib.mkDefault ["c-cpp" "javascript" "python" "rust" "go" "java"];
    services = {
      audio = {
        enable = lib.mkDefault true;
        bluetooth = lib.mkDefault true;
      };
      ssh.enable = lib.mkDefault true;
      xkb.enable = lib.mkDefault true;
      kmscon.enable = lib.mkDefault true;
    };
    shells = {
      fish.enable = lib.mkDefault true;
      git.enable = lib.mkDefault true;
      zsh.enable = lib.mkDefault true;
    };
    virtual = {
      nix-ld.enable = lib.mkDefault true;
      appimage.enable = lib.mkDefault true;
      container.enable = lib.mkDefault true;
      kvm.enable = lib.mkDefault true;
      waydroid.enable = lib.mkDefault true;
      i915-sriov.enable = lib.mkDefault true;
    };
  };

  desktop = {
    base.theme = lib.mkDefault "manual";
    dispMgr.noctalia-greeter.enable = lib.mkDefault true;
    winMgr = {
      niri.enable = lib.mkDefault true;
      labwc.enable = lib.mkDefault true;
    };
    shell = {
      _noctalia.enable = lib.mkDefault true;
      wall = {
        awww.enable = lib.mkDefault true;
        waypaper.enable = lib.mkDefault true;
      };
    };
    input = {
      rime.enable = lib.mkDefault true;
      fcitx5.enable = lib.mkDefault true;
    };
    term.kitty.enable = lib.mkDefault true;
    fileMgr = {
      thunar.enable = lib.mkDefault true;
      yazi.enable = lib.mkDefault true;
    };
    editor = {
      neovim.enable = lib.mkDefault true;
      vscodium.enable = lib.mkDefault true;
      zed.enable = lib.mkDefault true;
    };
    browser = {
      default = lib.mkDefault "brave";
      brave.enable = lib.mkDefault true;
    };
    media = {
      gwenview.enable = lib.mkDefault true;
      mpv.enable = lib.mkDefault true;
    };
  };

  apps = {
    toolkits = {
      disk.enable = lib.mkDefault true;
      localsend.enable = lib.mkDefault true;
      packages.enable = lib.mkDefault true;
      safeeyes.enable = lib.mkDefault true;
      typst.enable = lib.mkDefault true;
      vm-managers.enable = lib.mkDefault true;
    };

    services = {
      proxy.mihomo.enable = lib.mkDefault true;
      ai = {
        antigravity.enable = lib.mkDefault true;
        codex.enable = lib.mkDefault true;
        dsh.enable = lib.mkDefault true;
        opencode.enable = lib.mkDefault true;
        pi.enable = lib.mkDefault true;
      };
      k8s = {
        k3s.enable = lib.mkDefault true;
        kind.enable = lib.mkDefault true;
      };
      remote = {
        cloudflared.enable = lib.mkDefault true;
        private = {
          vnc = {
            enable = lib.mkDefault true;
            auto = lib.mkDefault true;
          };
          streaming = {
            enable = lib.mkDefault true;
            sunshine = lib.mkDefault true;
            moonlight = lib.mkDefault true;
          };
          easytier.enable = lib.mkDefault true;
        };
      };
    };

    pentest = {
      packages.enable = lib.mkDefault true;
      wireshark.enable = lib.mkDefault true;
      yakit.enable = lib.mkDefault true;
    };

    game = {
      gamepad = {
        enable = lib.mkDefault true;
        autoStart = lib.mkDefault true;
      };
      hmcl.enable = lib.mkDefault true;
      linuwowo.enable = lib.mkDefault true;
      steam.enable = lib.mkDefault true;
      wine.enable = lib.mkDefault true;
    };
  };
}
