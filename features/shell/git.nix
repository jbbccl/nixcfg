{
  config,
  lib,
  ...
}: let
  cfg = config.features.git;
in {
  options.features.git.enable = lib.mkEnableOption "git";

  config = lib.mkIf cfg.enable {
    programs.git = {
      enable = true;
      config.init.defaultBranch = "main";
    };
  };
}
