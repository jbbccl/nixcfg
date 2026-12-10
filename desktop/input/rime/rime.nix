{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.desktop.input.rime;
  rime-data = pkgs.runCommand "rime-data" {} ''
    mkdir -p $out
    ln -s ${pkgs.rime-ice}/share/rime-data/* $out/
    # build 必须由 librime 运行时可写，不能链到只读 /nix/store
    rm -f $out/build $out/default.yaml $out/custom_phrase.txt \
      $out/AGENTS.md $out/LICENSE $out/recipe.yaml $out/squirrel.yaml $out/weasel.yaml
    ln -sf ${./share}/* $out/
    test -e "$out/rime_ice.schema.yaml" && test ! -e "$out/build"
  '';
in {
  options.desktop.input.rime = {
    enable = lib.mkEnableOption "rime-ice";
    shareDir = lib.mkOption {
      type = lib.types.str;
      default = "/home/${username}/.local/share/rime";
      description = "共享 rime 数据目录 (在 ~/.local/share/ 下)";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = {lib, ...}: {
      home.file.${cfg.shareDir} = {
        source = rime-data;
        force = true;
        recursive = true;
      };

      home.activation.rimeDeployIfMissing = lib.hm.dag.entryAfter ["linkGeneration"] ''
        dir="${cfg.shareDir}"
        if [ -L "$dir/build" ]; then
          rm -f "$dir/build"
        fi
        if [ ! -f "$dir/build/default.yaml" ]; then
          mkdir -p "$dir/build"
          ${pkgs.librime}/bin/rime_deployer --build "$dir" "$dir" "$dir/build" || true
        fi
      '';
    };
  };
}
