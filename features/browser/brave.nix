{
  config,
  lib,
  options,
  pkgs,
  ...
}: let
  cfg = config.features.brave;
in {
  options.features.brave.enable = lib.mkEnableOption "brave browser";

  config = lib.mkIf cfg.enable {
    features = lib.optionalAttrs (options ? features.wm.browser) {
      wm.browser = lib.mkOverride 1200 ["brave"];
    };

    environment.systemPackages = [pkgs.brave];

    environment.etc."brave/policies/managed/debloat.json".text = builtins.toJSON {
      BraveRewardsDisabled = true;
      BraveAIChatEnabled = false;
      BraveVPNDisabled = true;
      BraveNewsDisabled = true;
      BraveTalkDisabled = true;
      BraveP3AEnabled = false;
      BraveStatsPingEnabled = false;
      BraveWebDiscoveryEnabled = false;
    };
  };
}
