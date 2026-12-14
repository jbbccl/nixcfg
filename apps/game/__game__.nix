{
  config,
  lib,
  ...
}: {
  imports = [
    ./wine.nix
    ./misc.nix
    ./linuwowo.nix
    ./gamepad
    ./steam.nix
  ];
}
