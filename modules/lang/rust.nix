{
  config,
  pkgs,
  lib,
  username,
  ...
}:
lib.mkIf (builtins.elem "rust" config.modules.lang.list) {
  home-manager.users.${username} = {
    home.packages = with pkgs; [
      rustup
      pkg-config
    ];
    home.sessionVariables = {
      RUSTUP_DIST_SERVER = "https://rsproxy.cn";
      RUSTUP_UPDATE_ROOT = "https://rsproxy.cn/rustup";
    };
  };
}
