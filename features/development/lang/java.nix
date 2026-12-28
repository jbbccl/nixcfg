{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.features.java;
in {
  options.features.java.enable = lib.mkEnableOption "the Java toolchain" // {
    default = builtins.elem "java" config.modules.lang.list;
  };

  config = lib.mkIf cfg.enable {
    # JBR 25 带原生 Wayland (WLToolkit)；需 Wayland 渲染 Swing 时传 -Dawt.toolkit.name=WLToolkit
    programs.java = {
      enable = true;
      package = pkgs.jetbrains.jdk-no-jcef;
    };
  };
}
