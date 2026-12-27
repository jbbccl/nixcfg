{pkgs, hosts}: let
  inherit (pkgs) lib;
  hostSwitches = _: host: let
    inherit (host) options config;
    opts = lib.collect lib.isOption {
      inherit (options) apps desktop modules;
      inherit (options.programs) virt-manager;
    };
    switches = builtins.filter (opt: (opt.visible or true) && lib.last opt.loc == "enable") opts;
    remote = config.apps.services.remote.private;
  in
    builtins.listToAttrs (map (opt: lib.nameValuePair (lib.showOption opt.loc) opt.value) switches)
    // {
      "apps.services.ai.apiKeyEnv.enable" = config.sops.secrets ? api-key-env;
      "apps.services.remote.private.streaming.sunshine" = remote.streaming.enable && remote.streaming.sunshine;
      "apps.services.remote.private.streaming.moonlight" = remote.streaming.enable && remote.streaming.moonlight;
      "apps.services.remote.private.vnc.auto" = remote.vnc.enable && remote.vnc.auto;
      "apps.game.gamepad.autoStart" = config.apps.game.gamepad.enable && config.apps.game.gamepad.autoStart;
      "modules.services.audio.bluetooth" = config.modules.services.audio.enable && config.modules.services.audio.bluetooth;
    };
  matrix = lib.mapAttrs hostSwitches hosts;
  names = builtins.attrNames matrix;
  keys = builtins.attrNames (lib.zipAttrs (builtins.attrValues matrix));
  cell = key: name:
    if matrix.${name}.${key} or false then "on" else "-";
  row = key: lib.concatStringsSep " " ([key] ++ map (cell key) names);
  table = lib.concatStringsSep "\n" (["OPTION ${lib.concatStringsSep " " names}"] ++ map row keys);
in {
  type = "app";
  program = toString (pkgs.writeShellScript "matrix" ''
    printf '%s\n' ${lib.escapeShellArg table} | ${pkgs.util-linux}/bin/column -t
  '');
}
