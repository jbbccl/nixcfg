{
  config,
  pkgs,
  lib,
  username,
  ...
}:
lib.mkIf (builtins.elem "c-cpp" config.modules.lang.list) {
  environment.systemPackages = with pkgs; [
    gcc
    clang-tools
    gnumake
    cmake
    just
    gdb
    lldb
    pkg-config

    openssl.dev
  ];
}
