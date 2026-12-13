{lib, ...}: {
  imports = [
    ./services/__services__.nix
    ./toolkits/__toolkits__.nix
    ./pentest/__pentest__.nix
    ./game/__game__.nix
  ];

  config.apps = lib.mkDefault {
    toolkits = {
      disk.enable = true;
      misc.enable = true;
      neovim.enable = true;
      typst.enable = true;
      git.enable = true;
      yazi.enable = true;
      mpv.enable = true;
    };

    services = {
      ai = {
        enable = true;
        pi.enable = true;
        dsh.enable = true;
        antigravity.enable = true;
      };
      proxy = {
        enable = true;
        mihomo.enable = true;
      };
      k8s.kind.enable = true;
    };

    pentest = {
      misc.enable = true;
      wireshark.enable = true;
      yakit.enable = true;
      yakit.chromePath = "/run/current-system/sw/bin/brave-origin";
    };

    game = {
      wine.enable = true;
    };
  };
}
