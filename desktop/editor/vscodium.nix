{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.editor.vscodium;
  codeAlias = pkgs.writeShellScriptBin "code" ''
    exec ${pkgs.vscodium}/bin/codium "$@"
  '';
  declarativeSettings = {
    "editor.fontSize" = 17;
    "window.zoomLevel" = 1;
    "editor.fontFamily" = "'Maple Mono NF CN', Maple Mono NF CN";
    "workbench.colorTheme" = "Catppuccin Macchiato";
    "basedpyright.analysis.typeCheckingMode" = "standard";
    # tectonic 按需拉取宏包，直连 data1.fullyjustified.net 不通，走 mihomo mixed-port
    "latex-workshop.latex.tools" = [
      {
        name = "tectonic";
        command = "tectonic";
        args = ["--synctex" "--keep-logs" "--print" "%DOC%.tex"];
        env = {
          HTTP_PROXY = "http://127.0.0.1:7897";
          HTTPS_PROXY = "http://127.0.0.1:7897";
        };
      }
    ];
    "latex-workshop.latex.recipes" = [
      {
        name = "tectonic";
        tools = ["tectonic"];
      }
    ];
    "latex-workshop.latex.recipe.default" = "tectonic";
  };
  declarativeSettingsFile =
    pkgs.writeText "vscode-declarative-settings.json"
    (builtins.toJSON declarativeSettings);
in {
  options.desktop.editor.vscodium.enable = lib.mkEnableOption "VSCodium GUI editor";

  config = lib.mkIf cfg.enable {
    programs.direnv.enable = true;
    
    home-manager.users.${username} = {lib, ...}: {
      programs.vscodium = {
        enable = true;
        # workaround 更新后插件安装流程变化，会把不可变扩展标记成已移除
        mutableExtensionsDir = false;
        profiles.default = {
          extensions = with pkgs.vscode-extensions; [
            catppuccin.catppuccin-vsc
            llvm-vs-code-extensions.vscode-clangd
            llvm-vs-code-extensions.lldb-dap
            ms-python.python
            ms-python.vscode-python-envs
            ms-python.debugpy
            # ms-pyright.pyright
            detachhead.basedpyright
            jnoortheen.nix-ide
            myriad-dreamin.tinymist
            james-yu.latex-workshop
            mkhl.direnv
          ];
          userSettings = {};
        };
      };
      home.activation.z_vscode_merge_settings = lib.hm.dag.entryAfter ["writeBoundary"] ''
        settings="$HOME/.config/VSCodium/User/settings.json"
        declarative="${declarativeSettingsFile}"
        mkdir -p "$(dirname "$settings")"
        tmp="$(mktemp "$settings.XXXXXX")"
        if [ -s "$settings" ]; then
          if ${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$settings" "$declarative" > "$tmp"; then
            chmod 644 "$tmp"
            mv "$tmp" "$settings"
          else
            rm -f "$tmp"
            echo "warn: skipped VSCodium settings merge (invalid JSON in $settings)" >&2
          fi
        else
          cp "$declarative" "$tmp"
          chmod 644 "$tmp"
          mv "$tmp" "$settings"
        fi
      '';
      home.packages = [codeAlias];
    };
  };
}
