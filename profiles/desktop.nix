{lib, ...}: {
  imports = [./base.nix];

  modules.services.audio = {
    enable = lib.mkDefault true;
    bluetooth = lib.mkDefault true;
  };

  desktop = {
    base.theme = lib.mkDefault "manual";
    dispMgr.noctalia-greeter.enable = lib.mkDefault true;
    winMgr.niri.enable = lib.mkDefault true;
    shell = {
      _noctalia.enable = lib.mkDefault true;
      wall.waypaper.enable = lib.mkDefault true;
    };
    input = {
      rime.enable = lib.mkDefault true;
      fcitx5.enable = lib.mkDefault true;
    };
    term.kitty.enable = lib.mkDefault true;
    fileMgr.thunar.enable = lib.mkDefault true;
    editor = {
      # vscodium.enable = lib.mkDefault true;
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
}
