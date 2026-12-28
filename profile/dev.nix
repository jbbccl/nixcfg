{lib, ...}: {
  features = lib.mkDefault {
    # 开发语言
    c-cpp.enable = true;
    javascript.enable = true;
    python.enable = true;
    rust.enable = true;
    go.enable = true;
    java.enable = true;

    # 命令行与容器
    zsh.enable = true;
    container.enable = true;
  };
}
