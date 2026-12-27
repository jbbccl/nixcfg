{lib, ...}: {
  modules = {
    lang = {
      c-cpp.enable = lib.mkDefault true;
      javascript.enable = lib.mkDefault true;
      python.enable = lib.mkDefault true;
      rust.enable = lib.mkDefault true;
      go.enable = lib.mkDefault true;
      java.enable = lib.mkDefault true;
    };
    shells.zsh.enable = lib.mkDefault true;
    virtual.container.enable = lib.mkDefault true;
  };
}
