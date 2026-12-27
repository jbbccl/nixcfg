{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  cfg = config.modules.lang.javascript;
in {
  options.modules.lang.javascript.enable = lib.mkEnableOption "the JavaScript toolchain" // {
    default = builtins.elem "javascript" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = with pkgs; [
        nodejs
        pnpm
        bun
      ];

      home.sessionVariables = {
        PNPM_HOME = "/home/${username}/.local/share/pnpm";
      };
      home.sessionPath = ["/home/${username}/.local/share/pnpm"];
    };
  };
}
