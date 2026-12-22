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
    ./typst.nix
    ./vm-managers.nix
    ./disk.nix
    ./safeeyes.nix
  ];
}
