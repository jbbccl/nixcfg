{
  config,
  pkgs,
}: name: pkg: binary:
if !config.features.apiKeyEnv.enable
then pkg
else
  pkgs.symlinkJoin {
    name = "${name}-wrapped";
    paths = [pkg];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/${binary} \
        --run 'if [ -r ${config.sops.secrets.api-key-env.path} ]; then set -a; . ${config.sops.secrets.api-key-env.path}; set +a; fi'
    '';
    meta = pkg.meta or {};
  }
