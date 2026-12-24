{
  config,
  pkgs,
  lib,
  username,
  ...
}:
lib.mkIf (builtins.elem "c-cpp" config.modules.lang.list) {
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
}
