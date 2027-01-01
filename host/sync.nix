{config, hostName, lib, self, ...}: let
  featuresFor = name:
    if name == hostName then config.features else self.nixosConfigurations.${name}.config.features;
  enabledHosts = app: lib.filter (name: (featuresFor name).${app}.enable or false);
  aiHosts = app: enabledHosts app ["lap" "pc"];
  hasAddr = f: (f.easytier.enable or false) && f.easytier.ipv4 != null;
  remote = lib.filterAttrs (n: f: n != hostName && (f.sync.enable or false) && hasAddr f)
    (lib.mapAttrs (n: _: featuresFor n) self.nixosConfigurations);
in {
  features.sync = {
    shares = {
      agy.hosts = aiHosts "antigravity";
      agy-annotations.hosts = aiHosts "antigravity";
      codex.hosts = aiHosts "codex";
      dsh.hosts = aiHosts "dsh";
      ludusavi.hosts = enabledHosts "ludusavi" ["lap" "pc"];
      minecraft.hosts = enabledHosts "hmcl" ["lap" "pc" "hjl"];
    };

    peers = lib.mkIf (hasAddr config.features)
      (lib.mapAttrs (_: f: lib.head (lib.splitString "/" f.easytier.ipv4)) remote);
  };
}
