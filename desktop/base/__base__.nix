{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.base;
  opt = t: d:
    lib.mkOption {
      type = t;
      default = d;
    };
in {
  imports = [
    ./gtk.nix
    ./qt.nix
  ];

  options.desktop.base = {
    theme = opt (lib.types.nullOr (lib.types.enum ["manual"])) null;
    fontName = opt lib.types.str "Maple Mono NF CN";
    fontSize = opt lib.types.int 12;
    iconThemeName = opt lib.types.str "Papirus-Dark";
    cursorName = opt lib.types.str "breeze_cursors";
    cursorSize = opt lib.types.int 24;
  };

  config = lib.mkMerge [
    {
      fonts = {
        packages = with pkgs; [
          maple-mono.NF-CN
          noto-fonts-color-emoji
          source-han-sans
          source-han-serif
        ];
        fontconfig.defaultFonts = {
          emoji = ["Noto Color Emoji"];
          monospace = [cfg.fontName];
          sansSerif = [cfg.fontName "Source Han Sans SC"];
          serif = [cfg.fontName "Source Han Serif SC"];
        };
      };
    }
    (lib.mkIf (cfg.theme != null) {
      programs.dconf.enable = true;
      # greeter 等系统用户看不到 home-manager 用户 profile，需装进系统路径
      environment.systemPackages = [pkgs.kdePackages.breeze];
      desktop.base.gtk.enable = lib.mkDefault true;
      desktop.base.qt.enable = lib.mkDefault true;

      home-manager.users.${username} = {
        home.packages = [
          (pkgs.catppuccin-papirus-folders.override {
            flavor = "macchiato";
            accent = "blue";
          })
        ];

        home.pointerCursor = {
          enable = true;
          gtk.enable = true;
          x11.enable = true;
          name = cfg.cursorName;
          package = pkgs.kdePackages.breeze;
          size = cfg.cursorSize;
        };
      };
    })
  ];
}
