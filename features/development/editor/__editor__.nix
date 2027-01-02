{
  config,
  lib,
  ...
}: let
  desktopFile = {
    winc = "winc.desktop";
    vscodium = "codium.desktop";
    zed = "dev.zed.Zed.desktop";
  };
  selected = desktopFile.${config.features.editor.default};
in {
  options.features.editor.default = lib.mkOption {
    type = lib.types.enum ["winc" "vscodium" "zed"];
    default = "winc";
    description = "默认文本编辑器，仅在对应编辑器启用时设置 MIME 关联";
  };

  imports = [
    ./neovim.nix
    ./vscodium.nix
    ./winc.nix
    ./zed.nix
  ];

  config = lib.mkIf (config.features.${config.features.editor.default}.enable or false) {
    xdg.mime.defaultApplications = lib.genAttrs [
      "text/plain"
      "text/markdown"
      "text/x-log"
      "application/json"
      "application/x-yaml"
      "application/toml"
      "application/x-shellscript"
      "application/x-zerosize"
    ] (_: selected);
  };
}
