{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.features.hmcl;
in {
  options.features.hmcl.enable = lib.mkEnableOption "HMCL (Minecraft launcher)";

  config = lib.mkIf cfg.enable {
    features =
      lib.optionalAttrs (options ? features.easytier) {
        easytier.allowedTCPPorts = [25565];
        easytier.allowedUDPPorts = [25565];
      }
      // lib.optionalAttrs (options ? features.sync) {
        sync.shares.minecraft = {
          path = lib.mkDefault "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
          ignorePatterns = lib.mkDefault ["session.lock"];
        };
      };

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
