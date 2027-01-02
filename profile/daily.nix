{lib, ...}: {
  features = lib.mkDefault {
    # 系统扩展
    audio.bluetooth = true;
    kmscon.enable = true;
    nix-ld.enable = true;
    portable.enable = true;

    # 桌面与输入法
    labwc.enable = true;
    waypaper.enable = true;
    rime.enable = true;
    fcitx5.enable = true;

    # 文件、编辑与影音
    thunar.enable = true;
    vscodium.enable = true;
    winc.enable = true;
    gwenview.enable = true;
    mpv.enable = true;

    # 实用工具与网络
    disk.enable = true;
    desktop-packages.enable = true;
    localsend.enable = true;
    typst.enable = true;
    mihomo.enable = true;
    sync.enable = true;
  };
}
