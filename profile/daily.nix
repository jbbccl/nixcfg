{lib, ...}: {
  modules = {
    services = {
      audio.bluetooth = lib.mkDefault true;
      kmscon.enable = lib.mkDefault true;
    };
    virtual = {
      nix-ld.enable = lib.mkDefault true;
      portable.enable = lib.mkDefault true;
    };
  };

  desktop = {
    winMgr.labwc.enable = lib.mkDefault true;
    shell.wall.waypaper.enable = lib.mkDefault true;
    input = {
      rime.enable = lib.mkDefault true;
      fcitx5.enable = lib.mkDefault true;
    };
    fileMgr.thunar.enable = lib.mkDefault true;
    editor = {
      vscodium.enable = lib.mkDefault true;
      zed.enable = lib.mkDefault true;
    };
    media = {
      gwenview.enable = lib.mkDefault true;
      mpv.enable = lib.mkDefault true;
    };
  };

  apps = {
    toolkits = {
      disk.enable = lib.mkDefault true;
      packages.enable = lib.mkDefault true;
      localsend.enable = lib.mkDefault true;
      typst.enable = lib.mkDefault true;
    };
    services.proxy.mihomo.enable = lib.mkDefault true;
  };
}

