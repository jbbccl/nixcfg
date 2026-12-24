{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchYarnDeps,
  yarnConfigHook,
  nodejs,
  electron,
  ungoogled-chromium,
  copyDesktopItems,
  makeDesktopItem,
  wrapGAppsHook3,
  makeWrapper,
  gsettings-desktop-schemas,
  glib,
  gtk3,
  gtk4,
  chromePath ? null,
}: let
  version = "v1.4.9-0925";

  chrome =
    if chromePath != null
    then chromePath
    else "${ungoogled-chromium}/bin/chromium";

  src = fetchFromGitHub {
    owner = "yaklang";
    repo = "yakit";
    tag = version;
    hash = "sha256-qV8jilDCPLOKKJJNXwxc52w+fhCtTwq6mkz7UJTvZBk=";
  };

  depsRoot = fetchYarnDeps {
    yarnLock = "${src}/yarn.lock";
    hash = "sha256-pDnbD2JOUt7sV8eT2cr4lhtVdxxO07ZCZoC9hzBbH/k=";
  };
  depsMain = fetchYarnDeps {
    yarnLock = "${src}/app/renderer/src/main/yarn.lock";
    hash = "sha256-tjsop4KYLjYt6vLFwjNZJHZbU9SAb44ZEIwJxvjzoH4=";
  };
  depsLink = fetchYarnDeps {
    yarnLock = "${src}/app/renderer/engine-link-startup/yarn.lock";
    hash = "sha256-frpHbNBJd3yWGjtn3anKxifCscogvM6pdtB9MsvevB0=";
  };

  desktopItem = makeDesktopItem {
    name = "yakit";
    exec = "yakit %U";
    icon = "yakit";
    desktopName = "Yakit";
    comment = "一体化网络安全测试平台";
    categories = ["Development" "Security"];
    startupWMClass = "yakit";
  };
in
  stdenv.mkDerivation {
    pname = "yakit";
    inherit version src;

    nativeBuildInputs = [nodejs yarnConfigHook copyDesktopItems wrapGAppsHook3 makeWrapper];

    # electron 的包装脚本与本包同闭包，保证符号链接/RUNPATH 引用的 store 路径不被 GC；
    # GTK/GIO 包用于 gappsWrapperArgs 生成与 nixpkgs electron 相同的运行环境
    buildInputs =
      [electron gsettings-desktop-schemas glib gtk3 gtk4]
      ++ lib.optional (chromePath == null) ungoogled-chromium;


    dontWrapGApps = true;
    dontYarnInstallDeps = true;

    postPatch = ''
      cat > electron-builder.nix.config.js <<EOF
      const base = require('./packageScript/electron-builder.config.js')
      module.exports = {
        ...base,
        electronDist: '${electron}/libexec/electron',
        files: [...base.files, '!electron-builder.nix.config.js'],
      }
      EOF
    '';

    buildPhase = ''
      runHook preBuild

      installYarnDeps() {
        pushd "$1" >/dev/null
        offlineCache="$2" yarnConfigHook
        popd >/dev/null
      }
      installYarnDeps . "${depsRoot}"
      installYarnDeps app/renderer/src/main "${depsMain}"
      installYarnDeps app/renderer/engine-link-startup "${depsLink}"

      # 1.4.9 起旧 CLI 命令 `render -b` 已删除, 等价命令为 `build` (主渲染端 vite build + link 端 tsc -b && vite build)
      node cli/cli.mjs build -v yakit

      # 新版 electron-builder.config.js 用 YAKIT_EDITION 选择发行版 (旧 PLATFORM 已失效)
      YAKIT_EDITION=yakit \
        node_modules/.bin/electron-builder build --linux --dir \
        --config ./electron-builder.nix.config.js

      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall

      ELECDIR="${electron}/libexec/electron"

      mkdir -p $out/lib/yakit/resources $out/bin

      cp "$ELECDIR/electron" $out/lib/yakit/yakit
      chmod +x $out/lib/yakit/yakit

      for f in "$ELECDIR"/*; do
        b="$(basename "$f")"
        if [ "$b" != "electron" ] && [ "$b" != "resources" ]; then
          ln -s "$f" "$out/lib/yakit/$b"
        fi
      done

      cp -a release/linux-unpacked/resources/app.asar $out/lib/yakit/resources/
      cp -a release/linux-unpacked/bins release/linux-unpacked/report $out/lib/yakit/


      gappsWrapperArgsHook
      # 隔离 HOME 到 ~/.local/share/yakit（先固定 XDG_* 与 XAUTHORITY，保住主题/字体/Electron userData/XWayland）
      makeWrapper $out/lib/yakit/yakit $out/bin/yakit \
        "''${gappsWrapperArgs[@]}" \
        --set CHROME_DEVEL_SANDBOX $out/lib/yakit/chrome-sandbox \
        --set ELECTRON_OZONE_PLATFORM_HINT auto \
        --set CHROME_PATH "${chrome}" \
        --run '
          export XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}"
          export XDG_CACHE_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}"
          export XDG_DATA_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}"
          export XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}"
          export XAUTHORITY="''${XAUTHORITY:-$HOME/.Xauthority}"
          export HOME="$XDG_DATA_HOME/yakit"
          mkdir -p "$HOME"
        ' \
        --add-flags --enable-wayland-ime

      # 图标
      for s in 128 256 512 800; do
        install -Dm644 app/assets/yakitlogo.png $out/share/icons/hicolor/''${s}x''${s}/apps/yakit.png
      done

      runHook postInstall
    '';

    desktopItems = [desktopItem];

    # 源码 + 三个 yarn 离线镜像；上层模块用它加入 system.extraDependencies，
    # 防止 nightly GC 回收后重建时重新下载（见 yakit.nix 的 keepFetchInputs）
    passthru.fetchInputs = [src depsRoot depsMain depsLink];

    meta = with lib; {
      description = "Yakit - 一体化网络安全测试平台(Wayland, Electron ${electron.version})";
      homepage = "https://github.com/yaklang/yakit";
      license = licenses.agpl3Plus;
      platforms = ["x86_64-linux"];
      mainProgram = "yakit";
    };
  }
