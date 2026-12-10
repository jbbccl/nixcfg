{
  config,
  lib,
  ...
}: {
  imports = [
    ./ai/__ai__.nix
    ./proxy/__proxy__.nix
    ./remote/__remote__.nix
    ./k8s/__k8s__.nix
  ];
}
