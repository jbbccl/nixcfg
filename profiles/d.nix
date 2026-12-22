{lib, ...}: {
  modules = {
    virtual = {
      container.enable = lib.mkDefault true;
      kvm.enable = lib.mkDefault true;
      waydroid.enable = lib.mkDefault true;
    };
    lang.list = lib.mkDefault ["c-cpp" "javascript" "python" "rust" "go" "java"];
    services.ssh.enable = lib.mkDefault true;
    shells.zsh.enable = lib.mkDefault true;
  };

  desktop.editor = {
    vscodium.enable = lib.mkDefault true;
    zed.enable = lib.mkDefault true;
  };

  apps.services.ai = {
    pi.enable = lib.mkDefault true;
    dsh.enable = lib.mkDefault true;
    antigravity.enable = lib.mkDefault true;
  };
}
