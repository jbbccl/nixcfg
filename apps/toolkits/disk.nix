{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.features.disk;
in {
  options.features.disk.enable = lib.mkEnableOption "disk tools";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      kdePackages.partitionmanager
    ];


    home-manager.users.${username} = {
      home.packages = with pkgs; [
        kdePackages.filelight
        _7zz-rar
        # 备份
        squashfsTools
        squashfuse
      ];
    };
  };
}
