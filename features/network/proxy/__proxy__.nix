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
    programs.bash.interactiveShellInit = builtins.readFile ./proxy.sh;
    programs.fish.shellInit = builtins.readFile ./proxy.fish;
    programs.zsh.interactiveShellInit = builtins.readFile ./proxy.sh;
  };
}
