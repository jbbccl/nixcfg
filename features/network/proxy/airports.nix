{
  config,
  lib,
}: let
  ids = ["01" "02"];
  toSecret = id: "airports/${id}";
  toPlaceholder = id: "AIRPORT${id}_URL_PLACEHOLDER";
in {
  secrets = lib.genAttrs (map toSecret ids) (_: {
    sopsFile = config.secrets.path + "/secrets.yaml";
  });

  substitute = template:
    lib.replaceStrings
    (map toPlaceholder ids)
    (map (id: config.sops.placeholder.${toSecret id}) ids)
    template;
}
