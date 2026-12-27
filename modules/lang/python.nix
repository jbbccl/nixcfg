{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  cfg = config.modules.lang.python;
in {
  options.modules.lang.python.enable = lib.mkEnableOption "the Python toolchain" // {
    default = builtins.elem "python" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = with pkgs; [
        python3
        uv
        virtualenv
      ];
      xdg.configFile."uv/uv.toml" = {
        text = ''
          [[index]]
          url = "https://pypi.tuna.tsinghua.edu.cn/simple"
          default = true
        '';
      };
    };
  };
}
