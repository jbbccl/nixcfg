{lib, ...}: let
  opt = t: d:
    lib.mkOption {
      type = t;
      default = d;
    };
in {
  options.core.host = {
    scale = opt lib.types.number 1;
    monitors =
      opt (lib.types.attrsOf (lib.types.submodule {
        options = {
          mode = opt (lib.types.nullOr lib.types.str) null;
          scale = opt (lib.types.nullOr lib.types.number) null;
          off = opt lib.types.bool false;
          transform = opt lib.types.str "normal";
          position =
            opt (lib.types.nullOr (lib.types.submodule {
              options = {
                x = lib.mkOption {type = lib.types.int;};
                y = lib.mkOption {type = lib.types.int;};
              };
            }))
            null;
        };
      }))
      {};
  };
}
