{config, hostName, lib, self, ...}: let
  featuresFor = name:
    if name == hostName then config.features else self.nixosConfigurations.${name}.config.features;
  enabledHosts = app: lib.filter (name: (featuresFor name).${app}.enable or false);
  hasAddr = f: (f.easytier.enable or false) && f.easytier.ipv4 != null;
  remote = lib.filterAttrs (n: f: n != hostName && (f.sync.enable or false) && hasAddr f)
    (lib.mapAttrs (n: _: featuresFor n) self.nixosConfigurations);
in {
  features.sync = {
    shares = {
      agy.hosts = enabledHosts "antigravity" ["lap" "pc"];
      agy-annotations.hosts = enabledHosts "antigravity" ["lap" "pc"];
      codex.hosts = enabledHosts "codex" ["lap" "pc"];
      dsh.hosts = enabledHosts "dsh" ["lap" "pc"];
      ludusavi.hosts = enabledHosts "ludusavi" ["lap" "pc"];
      minecraft.hosts = enabledHosts "hmcl" ["lap" "pc" "hjl"];
    };

    peers = lib.mkIf (hasAddr config.features)
      (lib.mapAttrs (_: f: lib.head (lib.splitString "/" f.easytier.ipv4)) remote);
  };
}
