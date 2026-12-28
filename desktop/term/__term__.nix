{
  config,
  pkgs,
  lib,
  ...
}: let
  xterm = pkgs.writeShellScriptBin "xterm" ''
    exec ${pkgs.kitty}/bin/kitty "$@"
  '';
in {
  imports = [
    ./kitty.nix
  ];

  config = lib.mkIf config.features.kitty.enable {
    environment.systemPackages = [xterm];
  };
}
