{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.vscodium;
  codeAlias = pkgs.writeShellScriptBin "code" ''
    exec ${pkgs.vscodium}/bin/codium "$@"
  '';
in {
  options.features.vscodium.enable = lib.mkEnableOption "VSCodium GUI editor";

  config = lib.mkIf cfg.enable {
    programs.direnv.enable = true;

    home-manager.users.${username} = {
      programs.vscodium = {
        enable = true;
        # workaround 更新后插件安装流程变化，会把不可变扩展标记成已移除
        mutableExtensionsDir = false;
        profiles.default = {
          mutableUserSettings = true;
          extensions = with pkgs.vscode-extensions; [
            catppuccin.catppuccin-vsc
            llvm-vs-code-extensions.vscode-clangd
            llvm-vs-code-extensions.lldb-dap
            ms-python.python
            ms-python.vscode-python-envs
            ms-python.debugpy
            detachhead.basedpyright
            jnoortheen.nix-ide
            myriad-dreamin.tinymist
            james-yu.latex-workshop
            mkhl.direnv
          ];
          userSettings = {
            "editor.fontSize" = 17;
            "window.zoomLevel" = 1;
            "editor.fontFamily" = "'${config.features.theme.fontName or "monospace"}', monospace";
            "workbench.colorTheme" = "Catppuccin Macchiato";
            "basedpyright.analysis.typeCheckingMode" = "standard";
            # tectonic 按需拉取宏包，直连 data1.fullyjustified.net 不通，走 mihomo mixed-port
            "latex-workshop.latex.tools" = [
              ({
                name = "tectonic";
                command = "tectonic";
                args = ["--synctex" "--keep-logs" "--print" "%DOC%.tex"];
              }
              // lib.optionalAttrs (config.features.mihomo.enable or false) {
                env = {
                  HTTP_PROXY = "http://127.0.0.1:7897";
                  HTTPS_PROXY = "http://127.0.0.1:7897";
                };
              })
            ];
            "latex-workshop.latex.recipes" = [
              {
                name = "tectonic";
                tools = ["tectonic"];
              }
            ];
            "latex-workshop.latex.recipe.default" = "tectonic";
          };
        };
      };
      home.packages = [codeAlias];
    };
  };
}
