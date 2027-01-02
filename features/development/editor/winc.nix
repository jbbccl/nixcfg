{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.winc;
  font = config.features.theme.fontName or "monospace";

  winc = pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "winc";
    version = "0.4.408";

    src = pkgs.fetchurl {
      url = "https://github.com/DEEIX-AI/Winc/releases/download/v${finalAttrs.version}/Winc-${finalAttrs.version}-linux-x64.deb";
      hash = "sha256-tKpVkBZYhQlzEa31PHWWFpDLCXgRJcL1y4gQcVDGxZk=";
    };

    nativeBuildInputs = with pkgs; [
      autoPatchelfHook
      dpkg
    ];

    buildInputs = [pkgs.stdenv.cc.cc.lib];

    # Wayland/X11/fontconfig 运行时通过 dlopen 加载，走 RPATH 避免污染内置终端的 LD_LIBRARY_PATH
    runtimeDependencies = map lib.getLib (with pkgs; [
      fontconfig
      libx11
      libxcb
      libxcursor
      libxi
      libxkbcommon
      libxrandr
      wayland
    ]);

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      dpkg-deb -x "$src" .
      mkdir -p "$out"
      cp -a usr/. "$out/"
      runHook postInstall
    '';

    meta = {
      description = "A lighter, faster desktop code editor";
      homepage = "https://winc.si";
      license = lib.licenses.gpl3Plus;
      platforms = ["x86_64-linux"];
      mainProgram = "winc";
    };
  });

  # 用 Winc 自带转换器从 catppuccin-vsc 生成原生主题 JSON
  catppuccinThemes = pkgs.runCommand "winc-catppuccin-themes" {} ''
    ${winc}/bin/winc plugin import-vscode \
      ${pkgs.vscode-extensions.catppuccin.catppuccin-vsc}/share/vscode/extensions/catppuccin.catppuccin-vsc \
      -o "$out"
  '';

  wincConfig = {
    editor = {
      inherit font;
      size = 17;
    };
    ui = {
      inherit font;
      zoom = 120;
    };
    terminal = {
      enabled = true;
      inherit font;
      size = 14;
    };
    git.enabled = true;
    theme = "dark";
    darkTheme = "catppuccin-macchiato";
    lightTheme = "catppuccin-latte";
  };
  wincConfigFile = pkgs.writeText "winc-config.json" (builtins.toJSON wincConfig);
in {
  options.features.winc.enable = lib.mkEnableOption "Winc GUI editor";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {
      config,
      lib,
      ...
    }: let
      wincConfigPath = "${config.xdg.configHome}/winc/config.json";
    in {
      home.packages = [winc];
      xdg.configFile = {
        "winc/themes/catppuccin-macchiato.json" = {
          force = true;
          source = "${catppuccinThemes}/themes/catppuccin-macchiato.json";
        };
        "winc/themes/catppuccin-latte.json" = {
          force = true;
          source = "${catppuccinThemes}/themes/catppuccin-latte.json";
        };
      };

      # 保持 config.json 可写，激活时递归合并 Nix 声明字段（同 vscodium mutableUserSettings）
      home.activation.wincMutableConfig = lib.hm.dag.entryAfter ["linkGeneration"] ''
        (
          cfg=${lib.escapeShellArg wincConfigPath}
          if [[ -L "$cfg" && ! -e "$cfg" ]]; then
            errorEcho "Broken symlink at '$cfg'; leaving it unchanged."
            exit 1
          fi
          if [[ -e "$cfg" ]]; then
            if ! merged="$(${pkgs.jq}/bin/jq -s -e --slurpfile s ${wincConfigFile} '
              if length == 0 then $s[0]
              elif length == 1 and (.[0] | type == "object") then .[0] * $s[0]
              else error("not a JSON object")
              end
            ' "$cfg" 2>/dev/null)"; then
              errorEcho "Cannot parse Winc config at '$cfg' as a JSON object; leaving it unchanged."
              exit 1
            fi
          else
            merged="$(${pkgs.jq}/bin/jq . ${wincConfigFile})"
          fi

          if [[ -v DRY_RUN ]]; then
            echo "Would update Winc config at '$cfg'"
            exit 0
          fi

          mkdir -p "$(dirname "$cfg")"
          tmp="$(mktemp "$cfg.tmp.XXXXXX")"
          trap 'rm -f -- "$tmp"' EXIT
          printf '%s\n' "$merged" > "$tmp"
          chmod 644 "$tmp"
          if [[ ! -L "$cfg" && -f "$cfg" ]] && cmp -s -- "$tmp" "$cfg"; then
            exit 0
          fi
          mv -f -- "$tmp" "$cfg"
        )
      '';
    };
  };
}
