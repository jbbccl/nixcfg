{lib, ...}: {
  features = lib.mkDefault {
    # 系统与命令行
    audio.enable = true;
    xkb.enable = true;
    fish.enable = true;
    git.enable = true;

    # 登录与桌面
    theme.mode = "manual";
    noctalia-greeter.enable = true;
    niri.enable = true;
    noctalia.enable = true;

    # 常用应用
    kitty.enable = true;
    neovim.enable = true;
    yazi.enable = true;
    brave-origin.enable = true;
  };
}
