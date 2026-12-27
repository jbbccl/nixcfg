{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  cfg = config.modules.lang.go;
in {
  options.modules.lang.go.enable = lib.mkEnableOption "the Go toolchain" // {
    default = builtins.elem "go" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = with pkgs; [
        go
        gopls
        golangci-lint
        gofumpt
      ];
      home.sessionVariables = {
        GOPROXY = "https://goproxy.cn,direct";
      };
      home.sessionPath = ["/home/${username}/go/bin"];
    };
  };
}
