{
  config,
  lib,
  ...
}: let
  cfg = config.features.mihomo;
in {
  imports = [
    ./mihomo/__mihomo__.nix
  ];

  config = lib.mkIf cfg.enable {
    programs.fish.shellInit = builtins.readFile ./proxy.fish;
    programs.zsh.shellInit = builtins.readFile ./proxy.sh;
  };
}
