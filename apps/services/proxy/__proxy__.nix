{
  config,
  lib,
  ...
}: let
  cfg = config.apps.services.proxy;
in {
  imports = [
    ./mihomo/__mihomo__.nix
  ];

  config = lib.mkIf cfg.mihomo.enable {
    programs.fish.shellInit = builtins.readFile ./proxy.fish;
    programs.zsh.shellInit = builtins.readFile ./proxy.sh;
  };
}
