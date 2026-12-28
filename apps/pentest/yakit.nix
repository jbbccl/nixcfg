{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.yakit;

  yakit = pkgs.callPackage ./yakit-package.nix {
    inherit (cfg) chromePath;
  };
in {
  options.features.yakit.enable = lib.mkEnableOption "Yakit（Wayland 原生构建，新版 Electron 运行时）";

  options.features.yakit.chromePath = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = ''
      覆盖 Chrome/Chromium 可执行文件路径（Yakit 浏览器调试 / MITM 抓包依赖 chrome-launcher）。
      为 null 时默认捆绑 nixpkgs ungoogled-chromium 并自动设置 CHROME_PATH；
      也可设为其它路径，例如 google-chrome / brave 的可执行文件（如 /run/current-system/sw/bin/google-chrome-stable）。
    '';
  };

  options.features.yakit.keepFetchInputs = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      把源码 tarball 与三个 yarn 离线依赖镜像（约 1GB）加入系统闭包，
      避免 GC（如 nix.gc.automatic）回收后重建时重新下载。
      设为 false 可减小系统闭包，但 GC 后首次重建需联网重新拉取。
    '';
  };

  config = lib.mkIf cfg.enable {
    system.extraDependencies = lib.optionals cfg.keepFetchInputs yakit.fetchInputs;
    home-manager.users.${username}.home.packages = [yakit];
  };
}
