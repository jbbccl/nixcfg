{
  config,
  pkgs,
  preRun ? "",
}: name: pkg: binary: let
  setup = preRun + pkgs.lib.optionalString (config.sops.secrets ? api-key-env) ''
    if [ -r ${config.sops.secrets.api-key-env.path} ]; then set -a; . ${config.sops.secrets.api-key-env.path}; set +a; fi
  '';
in
if setup == ""
then pkg
else
  pkgs.symlinkJoin {
    name = "${name}-wrapped";
    paths = [pkg];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/${binary} --run ${pkgs.lib.escapeShellArg setup}
    '';
    meta = pkg.meta or {};
  }
