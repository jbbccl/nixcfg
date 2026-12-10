{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.services.k8s.kind;
in {
  options.apps.services.k8s.kind.enable = lib.mkEnableOption "kind (Kubernetes in Podman)";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = [pkgs.kind];
    environment.sessionVariables.KIND_EXPERIMENTAL_PROVIDER = "podman";
  };
}
