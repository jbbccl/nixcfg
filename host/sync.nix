{config, hostName, lib, self, ...}: let
  featuresFor = name:
    if name == hostName then config.features else self.nixosConfigurations.${name}.config.features;
  enabledHosts = app: lib.filter (name: (featuresFor name).${app}.enable or false) ["lap" "pc"];
  hasAddr = f: (f.easytier.enable or false) && f.easytier.ipv4 != null;
  remote = lib.filterAttrs (n: f: n != hostName && (f.sync.enable or false) && hasAddr f)
    (lib.mapAttrs (n: _: featuresFor n) self.nixosConfigurations);
in {
  features.sync = {
    shares = {
      agy.hosts = enabledHosts "antigravity";
      codex.hosts = enabledHosts "codex";
      dsh.hosts = enabledHosts "dsh";
      minecraft = {
        # mode = lib.mkDefault "zstd";
        path = lib.mkDefault "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
        hosts = ["lap" "pc" "hjl"];
        ignorePatterns = ["session.lock"];
      };
    };

    peers = lib.mkIf (hasAddr config.features)
      (lib.mapAttrs (_: f: lib.head (lib.splitString "/" f.easytier.ipv4)) remote);
  };
}
