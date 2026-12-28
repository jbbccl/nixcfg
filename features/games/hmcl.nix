{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.hmcl;
in {
  options.features.hmcl.enable = lib.mkEnableOption "HMCL (Minecraft launcher)";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      (pkgs.hmcl.override {
        minecraftJdks = [
          pkgs.temurin-jre-bin-8
          (pkgs.jdk.override {enableJavaFX = true;})
          pkgs.jdk25
        ];
      })
    ];
  };
}
