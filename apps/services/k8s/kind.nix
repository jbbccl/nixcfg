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
    environment.sessionVariables = {
      KIND_EXPERIMENTAL_PROVIDER = "podman";
      # k3s 内置 kubectl 默认只读 k3s.yaml，显式合并以同时识别 kind
      KUBECONFIG = "$HOME/.kube/config:/etc/rancher/k3s/k3s.yaml";
    };
  };
}
