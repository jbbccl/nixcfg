{
  config,
  lib,
  pkgs,
  username,
  ...
}: {
  imports = [
    ./packages.nix
    ./localsend.nix
    ./gwenview.nix
    ./typst.nix
    ./vm-managers.nix
    ./disk.nix
    ./safeeyes.nix
    ./mpv.nix
  ];
}
