{
  config,
  lib,
  pkgs,
  username,
  ...
}: {
  imports = [
    ./git.nix
    ./neovim.nix
    ./yazi/yazi.nix
    ./misc.nix
    ./typst.nix
    ./vm-managers.nix
    ./disk.nix
    ./safeeyes.nix
    ./mpv.nix
  ];
}
