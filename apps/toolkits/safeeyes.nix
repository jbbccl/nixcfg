{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.toolkits.safeeyes;
in {
  options.apps.toolkits.safeeyes.enable = lib.mkEnableOption "SafeEyes eye strain prevention";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = [pkgs.safeeyes];

      systemd.user.services.safeeyes = {
        Unit = {
          Description = "SafeEyes eye strain prevention";
          After = ["graphical-session.target"];
          PartOf = ["graphical-session.target"];
        };
        Service = {
          ExecStart = "${pkgs.safeeyes}/bin/safeeyes";
          Restart = "on-failure";
        };
        Install = {
          WantedBy = ["graphical-session.target"];
        };
      };
    };
  };
}
