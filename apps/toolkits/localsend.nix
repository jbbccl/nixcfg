{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.toolkits.localsend;

  # 2026-12-07 localsend libz.so.1 not found
  localsend = pkgs.symlinkJoin {
    name = "localsend";
    paths = [pkgs.localsend];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      rm $out/bin/localsend_app
      makeWrapper ${pkgs.localsend}/app/localsend/localsend_app $out/bin/localsend_app \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pkgs.zlib]}
    '';
  };
in {
  options.apps.toolkits.localsend.enable = lib.mkEnableOption "LocalSend LAN file sharing";

  config = lib.mkIf cfg.enable {
    networking.firewall = {
      allowedTCPPorts = [53317];
      allowedUDPPorts = [53317];
    };

    home-manager.users.${username}.home.packages = [localsend];
  };
}
