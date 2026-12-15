{lib, ...}: {
  imports = [
    ./base/__base__.nix
    ./dispMgr/__dispMgr__.nix
    ./winMgr/__winMgr__.nix
    ./shell/__shell__.nix
    ./input/__input__.nix
    ./term/__term__.nix
    ./fileMgr/__fileMgr__.nix
    ./browser/__browser__.nix
    ./editor/__editor__.nix
  ];

  config.desktop = lib.mkDefault {
    base.theme = "manual";

    dispMgr.noctalia-greeter.enable = true;

    winMgr = {
      base.enable = true;
      niri.enable = true;
      labwc.enable = true;
    };

    shell = {
      _noctalia.enable = true;
      wall.enable = true;
    };

    input = {
      rime.enable = true;
      fcitx5.enable = true;
    };

    term.kitty.enable = true;
    fileMgr = {
      thunar.enable = true;
      yazi.enable = true;
    };

    editor = {
      neovim.enable = true;
      vscodium.enable = true;
      zed.enable = true;
    };

    browser = {
      default = "brave";
      brave.enable = true;
    };
  };
}
