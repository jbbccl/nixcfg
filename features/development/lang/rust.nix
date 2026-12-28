{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  cfg = config.features.rust;
in {
  options.features.rust.enable = lib.mkEnableOption "the Rust toolchain" // {
    default = builtins.elem "rust" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      home.packages = with pkgs; [
        rustup
        pkg-config
      ];
      home.sessionPath = ["$HOME/.cargo/bin"];
      home.sessionVariables = {
        RUSTUP_DIST_SERVER = "https://rsproxy.cn";
        RUSTUP_UPDATE_ROOT = "https://rsproxy.cn/rustup";
      };
    };
  };
}
