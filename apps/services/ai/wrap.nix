{
  config,
  pkgs,
}: name: pkg: binary:
if !config.apps.services.ai.apiKeyEnv.enable
then pkg
else
  pkgs.writeShellScriptBin name ''
    if [ -r ${config.sops.secrets.api-key-env.path} ]; then
      set -a
      source ${config.sops.secrets.api-key-env.path}
      set +a
    fi
    exec ${pkg}/bin/${binary} "$@"
  ''
