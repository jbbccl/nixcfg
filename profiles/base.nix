{lib, ...}: {
  modules = {
    services.xkb.enable = lib.mkDefault true;
    shells = {
      fish.enable = lib.mkDefault true;
      git.enable = lib.mkDefault true;
    };
  };

  desktop = {
    editor.neovim.enable = lib.mkDefault true;
    fileMgr.yazi.enable = lib.mkDefault true;
  };
}
