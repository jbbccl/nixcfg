{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.kind;
in {
  options.features.kind.enable = lib.mkEnableOption "kind (Kubernetes in Podman)";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages =
      [pkgs.kind]
      ++ lib.optional (!(config.features.k3s.enable or false)) pkgs.kubectl;
    environment.sessionVariables =
      lib.optionalAttrs (config.features.container.enable or false) {
        KIND_EXPERIMENTAL_PROVIDER = "podman";
      }
      // lib.optionalAttrs (config.features.k3s.enable or false) {
        # k3s 内置 kubectl 默认只读 k3s.yaml，显式合并以同时识别 kind
        KUBECONFIG = "$HOME/.kube/config:/etc/rancher/k3s/k3s.yaml";
      };
  };
}
