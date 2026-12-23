{lib, ...}: {
  modules = {
    services = {
      audio.enable = lib.mkDefault true;
      xkb.enable = lib.mkDefault true;
    };
    shells = {
      fish.enable = lib.mkDefault true;
      git.enable = lib.mkDefault true;
    };
  };

  desktop = {
    base.theme = lib.mkDefault "manual";
    dispMgr.noctalia-greeter.enable = lib.mkDefault true;
    winMgr.niri.enable = lib.mkDefault true;
    shell._noctalia.enable = lib.mkDefault true;
    term.kitty.enable = lib.mkDefault true;
    editor.neovim.enable = lib.mkDefault true;
    fileMgr.yazi.enable = lib.mkDefault true;
    browser = {
      default = lib.mkDefault "brave";
      brave.enable = lib.mkDefault true;
    };
  };
}
