{
  config,
  lib,
  username,
  ...
}: let
  cfg = config.modules.shells.git;
in {
  options.modules.shells.git.enable = lib.mkEnableOption "git";

  config = lib.mkIf cfg.enable {
    programs.git = {
      enable = true;
      config =
        {
          init.defaultBranch = "main";
        }
        // lib.optionalAttrs (username == "e") {
          user = {
            name = "jbbccl";
            email = "184189677+jbbccl@users.noreply.github.com";
          };
        };
    };
  };
}
