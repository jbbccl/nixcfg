{lib, ...}: {
  programs.virt-manager.enable = lib.mkDefault true;

  features = lib.mkDefault {
    c-cpp.enable = true;
    javascript.enable = true;
    python.enable = true;
    rust.enable = true;
    go.enable = true;
    java.enable = true;

    # 系统与命令行
    audio.enable = true;
    audio.bluetooth = true;
    ssh.enable = true;
    xkb.enable = true;
    kmscon.enable = true;
    fish.enable = true;
    git.enable = true;
    zsh.enable = true;
    nix-ld.enable = true;
    portable.enable = true;

    # 容器与虚拟化
    container.enable = true;
    kvm.enable = true;
    waydroid.enable = true;
    i915-sriov.enable = true;

    # 登录与桌面
    theme.mode = "manual";
    noctalia-greeter.enable = true;
    niri.enable = true;
    labwc.enable = true;
    noctalia.enable = true;
    awww.enable = true;
    waypaper.enable = true;

    # 输入法
    rime.enable = true;
    fcitx5.enable = true;

    # 终端与文件管理
    kitty.enable = true;
    thunar.enable = true;
    yazi.enable = true;

    # 编辑器、浏览器与影音
    neovim.enable = true;
    vscodium.enable = true;
    winc.enable = true;
    zed.enable = true;
    brave-origin.enable = true;
    brave.enable = true;
    gwenview.enable = true;
    mpv.enable = true;

    # 实用工具与网络
    disk.enable = true;
    localsend.enable = true;
    desktop-packages.enable = true;
    safeeyes.enable = true;
    typst.enable = true;
    mihomo.enable = true;

    # AI 助手
    antigravity.enable = true;
    codex.enable = true;
    dsh.enable = true;
    opencode.enable = true;
    pi.enable = true;

    # 集群与远程访问
    k3s.enable = true;
    kind.enable = true;
    cloudflared.enable = true;
    vnc.enable = true;
    vnc.auto = true;
    sunshine.enable = true;
    moonlight.enable = true;
    easytier.enable = true;

    # 安全测试
    pentest-packages.enable = true;
    wireshark.enable = true;
    yakit.enable = true;

    # 游戏与兼容层
    gamepad.enable = true;
    gamepad.autoStart = true;
    hmcl.enable = true;
    linuwowo.enable = true;
    steam.enable = true;
    wine.enable = true;
  };
}
