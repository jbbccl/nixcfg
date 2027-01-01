{
  config,
  hostName,
  lib,
  options,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.ludusavi;
  home = config.users.users.${username}.home;
  root = ".local/share/ludusavi/backups";
  shared = config.features.sync.shares.ludusavi.hosts or [];
  hosts =
    if (config.features.sync.enable or false) && lib.elem hostName shared
    then lib.unique shared
    else [hostName];
  settings = {
    manifest.enable = false;
    backup = {
      path = "${home}/${root}/${hostName}";
      format.chosen = "zip";
      retention.full = 5;
    };
    restore.path = settings.backup.path;
  };
  ludu = pkgs.writeShellScriptBin "ludu" ''
    exec ${lib.getExe pkgs.python3} ${./ludu.py} ${lib.getExe pkgs.ludusavi} ${lib.escapeShellArg (builtins.toJSON (settings // {inherit hosts;}))} "$@"
  '';
in {
  options.features.ludusavi.enable = lib.mkEnableOption "Ludusavi 游戏存档备份与恢复";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.sync) {
      sync.shares.ludusavi.path = root;
    };

    home-manager.users.${username} = {
      home.packages = [pkgs.ludusavi ludu];
      xdg.configFile."ludusavi/config.yaml".text = builtins.toJSON settings;
    };
  };
}
