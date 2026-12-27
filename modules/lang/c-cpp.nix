{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  cfg = config.modules.lang.c-cpp;
in {
  options.modules.lang.c-cpp.enable = lib.mkEnableOption "the C/C++ toolchain" // {
    default = builtins.elem "c-cpp" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = with pkgs; [
      gcc
      clang-tools
      gnumake
      cmake
      just
      gdb
      lldb
      pkg-config
    ];
  };
}
