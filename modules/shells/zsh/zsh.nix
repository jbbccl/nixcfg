{
  config,
  lib,
  username,
  ...
}: let
  cfg = config.modules.shells.zsh;
in {
  options.modules.shells.zsh.enable = lib.mkEnableOption "zsh shell";

  config = lib.mkIf cfg.enable {
    programs.zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestions.enable = true;
      syntaxHighlighting.enable = true;
    };

    home-manager.users.${username} = {
      home.sessionVariables.ZDOTDIR = "/home/${username}/.config/zsh";

      xdg.configFile."zsh/.zshrc" = {
        force = true;
        source = ./config/.zshrc;
      };
    };
  };
}
