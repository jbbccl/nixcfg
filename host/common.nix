{lib, ...}: {
  imports = [
    ../apps/__apps__.nix
    ../core/__core__.nix
    ../desktop/__desktop__.nix
    ../modules/__modules__.nix
    ../secrets/__secrets__.nix
  ];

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
