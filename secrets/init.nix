{
  pkgs,
  hosts,
  root,
}: let
  inherit (pkgs) lib;
  pyyaml = pkgs.python3.withPackages (p: [p.pyyaml]);

  manifest = host: let
    cfg = (host.extendModules {
      modules = [{secrets.ignoreMissing = true;}];
    }).config;
    grouped =
      lib.groupBy
      (s: builtins.unsafeDiscardStringContext (lib.removePrefix "${root}/" (toString s.sopsFile)))
      (builtins.attrValues cfg.sops.secrets);
  in
    pkgs.writeText "secrets.json" (builtins.toJSON {
      ageKeyFile = cfg.sops.age.keyFile;
      files = lib.mapAttrsToList (path: items: let
        keys = lib.unique (lib.filter (k: k != "") (map (s: s.key) items));
      in {
        inherit path keys;
        format = (builtins.head items).format;
        template = lib.foldl' (acc: k: lib.recursiveUpdate acc (lib.setAttrByPath (lib.splitString "/" k) "")) {} keys;
      }) grouped;
    });

  hostCases = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: host: let
    hn = host.config.networking.hostName;
    pattern =
      if hn == name
      then lib.escapeShellArg name
      else "${lib.escapeShellArg name}|${lib.escapeShellArg hn}";
  in ''
    ${pattern}) manifest=${manifest host} ;;
  '') hosts);
in {
  type = "app";
  program = toString (pkgs.writeShellScript "secrets" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.jq pkgs.sops]}''${PATH:+:$PATH}

    if [ "$#" -gt 1 ] || [ ! -f flake.nix ] || [ ! -f .sops.yaml ]; then
      echo "请在仓库根目录运行：nix run .#secrets [-- <主机>]" >&2
      exit 2
    fi

    host="''${1:-$(uname -n)}"
    host="''${host%%.*}"
    case "$host" in
      ${hostCases}
      *) echo "未知主机：$host" >&2; exit 2 ;;
    esac

    age_key=$(jq -r '.ageKeyFile // empty' "$manifest")
    if [ -z "''${SOPS_AGE_KEY_FILE:-}" ] && [ -n "$age_key" ] && [ -r "$age_key" ]; then
      export SOPS_AGE_KEY_FILE="$age_key"
    fi

    tmpdir=""
    cleanup() { if [ -n "$tmpdir" ]; then rm -rf "$tmpdir"; fi; }
    trap cleanup EXIT

    mapfile -t items < <(jq -c '.files[]' "$manifest")
    for item in "''${items[@]}"; do
      path=$(jq -r '.path' <<< "$item")
      format=$(jq -r '.format' <<< "$item")
      keys=$(jq -c '.keys' <<< "$item")
      template=$(jq -c '.template' <<< "$item")

      case "$path" in
        ""|/*|..|../*|*/..|*/../*) echo "无效路径：$path" >&2; exit 1 ;;
      esac
      if [ -L "$path" ]; then
        echo "拒绝修改符号链接：$path" >&2
        exit 1
      fi

      dir=$(dirname "$path")
      base=$(basename "$path")

      if [ ! -e "$path" ]; then
        mkdir -p "$dir"
        tmpdir=$(mktemp -d "$dir/.sops-init.XXXXXX")
        case "$format" in
          yaml) printf '%s\n' "$template" | sops --config .sops.yaml encrypt --filename-override "$path" --input-type json --output-type yaml > "$tmpdir/$base" ;;
          json) printf '{}\n' | sops --config .sops.yaml encrypt --filename-override "$path" --input-type json --output-type json > "$tmpdir/$base" ;;
          *) printf "" | sops --config .sops.yaml encrypt --filename-override "$path" --input-type "$format" --output-type "$format" > "$tmpdir/$base" ;;
        esac
        mv "$tmpdir/$base" "$path"
        rmdir "$tmpdir"
        tmpdir=""
        echo "已创建 $path"
      elif [ "$format" = "yaml" ] && [ "$keys" != "[]" ]; then
        doc=$(${pyyaml}/bin/python3 -c 'import json,sys,yaml; print(json.dumps(yaml.load(open(sys.argv[1]), Loader=yaml.BaseLoader) or {}))' "$path")
        missing=$(jq -rn --argjson doc "$doc" --argjson keys "$keys" '
          def check($p):
            if ($p | length) == 0 then true
            elif type != "object" then error("字段结构冲突")
            elif has($p[0]) then .[$p[0]] | check($p[1:])
            else false
            end;
          $keys[] | split("/") as $p | select($doc | check($p) | not) | $p | map("[" + tojson + "]") | join("")
        ')
        if [ -n "$missing" ]; then
          tmpdir=$(mktemp -d "$dir/.sops-init.XXXXXX")
          cp -p "$path" "$tmpdir/$base"
          while IFS= read -r idx; do
            sops set "$tmpdir/$base" "$idx" '""' >/dev/null
          done <<< "$missing"
          mv -f "$tmpdir/$base" "$path"
          rmdir "$tmpdir"
          tmpdir=""
          echo "已补齐 $path"
        fi
      fi
    done
  '');
}
