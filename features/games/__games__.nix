{
  config,
  lib,
  ...
}: {
  imports = [
    ./wine.nix
    ./hmcl.nix
    ./linuwowo.nix
    ./gamepad
    ./steam.nix
  ];
}
