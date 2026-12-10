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

  environment.variables = {
    PKG_CONFIG_PATH = ["${pkgs.openssl.dev}/lib/pkgconfig"];
    C_INCLUDE_PATH = ["${pkgs.openssl.dev}/include"];
    CPLUS_INCLUDE_PATH = ["${pkgs.openssl.dev}/include"];
    LIBRARY_PATH = ["${pkgs.openssl.out}/lib"];
  };
}
