{lib, ...}: {
  imports = [./desktop.nix];

  modules = {
    services.kmscon.enable = lib.mkDefault true;
    virtual = {
      nix-ld.enable = lib.mkDefault true;
      appimage.enable = lib.mkDefault true;
    };
  };

  desktop.winMgr.labwc.enable = lib.mkDefault true;

  apps = {
    toolkits = {
      disk.enable = lib.mkDefault true;
      packages.enable = lib.mkDefault true;
      localsend.enable = lib.mkDefault true;
      typst.enable = lib.mkDefault true;
    };
    services.proxy.mihomo.enable = lib.mkDefault true;
    game.wine.enable = lib.mkDefault true;
  };
}
