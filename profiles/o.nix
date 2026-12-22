{lib, ...}: {
  modules.virtual = {
    container.enable = lib.mkDefault true;
    kvm.enable = lib.mkDefault true;
    waydroid.enable = lib.mkDefault true;
  };

  apps = {
    toolkits.vm-managers.enable = lib.mkDefault true;
    services.k8s.kind.enable = lib.mkDefault true;
  };
}
