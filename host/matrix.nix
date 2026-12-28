{pkgs, hosts, root}: let
  inherit (pkgs) lib;
  category = opt: let
    file = lib.findFirst (lib.hasPrefix "${root}/") null opt.declarations;
    dir = dirOf (lib.removePrefix "${root}/" file);
    name = builtins.elemAt opt.loc 1;
  in
    if file == null then "NixOS"
    else if lib.removePrefix "_" (baseNameOf dir) == name then dirOf dir
    else dir;
  describe = opt: enabled: {
    inherit enabled;
    option = lib.showOption opt.loc;
    files = map (lib.removePrefix "${root}/") opt.files;
    group = category opt;
    description = lib.removeSuffix "." (lib.removePrefix "Whether to enable "
      (builtins.head (lib.splitString "\n" (opt.description or ""))));
  };
  hostSwitches = _: host: let
    inherit (host) options config;
    inherit (config) features;
    opts = options.features;
    toggles = lib.filterAttrs (_: feature: feature ? enable) opts;
    streaming = config.apps.services.remote.private.streaming.enable;
  in
    lib.mapAttrs (_: feature: describe feature.enable feature.enable.value) toggles
    // {
      theme = describe opts.theme.mode (features.theme.mode != null);
      virt-manager = describe options.programs.virt-manager.enable config.programs.virt-manager.enable;
      apiKeyEnv = describe opts.apiKeyEnv.enable (config.sops.secrets ? api-key-env);
      sunshine = describe opts.sunshine.enable (streaming && features.sunshine.enable);
      moonlight = describe opts.moonlight.enable (streaming && features.moonlight.enable);
      "vnc.auto" = describe opts.vnc.auto (features.vnc.enable && features.vnc.auto);
      "gamepad.autoStart" = describe opts.gamepad.autoStart (features.gamepad.enable && features.gamepad.autoStart);
      "audio.bluetooth" = describe opts.audio.bluetooth (features.audio.enable && features.audio.bluetooth);
    };
  matrix = lib.mapAttrs hostSwitches hosts;
  names = builtins.attrNames matrix;
  entries = lib.zipAttrsWith (_: builtins.head) (builtins.attrValues matrix);
  groups = lib.groupBy (key: entries.${key}.group) (builtins.attrNames entries);
  cell = key: name:
    if matrix.${name}.${key}.enabled or false then "on" else "-";
  line = lib.concatStringsSep "\t";
  row = key: line (["  ${key}"] ++ map (cell key) names ++ [entries.${key}.description]);
  header = line (["FEATURE"] ++ names ++ ["DESCRIPTION"]);
  section = group: keys: "[${group}]\n" + lib.concatMapStringsSep "\n" row keys;
  table = lib.concatStringsSep "\n\n" ([header] ++ lib.mapAttrsToList section groups);
in {
  matrix = {
    type = "app";
    program = toString (pkgs.writeShellScript "matrix" ''
      printf '%s\n' ${lib.escapeShellArg table} | ${pkgs.util-linux}/bin/column -t -L -s $'\t'
    '');
  };
  explain = {
    type = "app";
    program = toString (pkgs.writeShellScript "explain" ''
      if [[ $# != 2 ]]; then
        echo "用法：nix run .#explain -- <主机> <功能>" >&2
        exit 2
      fi
      ${pkgs.jq}/bin/jq -er --arg host "$1" --arg key "$2" '
        .[$host][$key] // error("未知主机或功能，请用 nix run .#matrix 查看")
        | "\($host)  \(.option)  \(if .enabled then "on" else "off" end)", .files[]
      ' <<< ${lib.escapeShellArg (builtins.toJSON matrix)}
    '');
  };
}
