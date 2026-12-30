{config, hostName, lib, self, ...}: let
  workstations = ["lap" "pc"];
  featuresFor = name:
    if name == hostName then config.features else self.nixosConfigurations.${name}.config.features;
  enabledHosts = app: lib.filter (name: (featuresFor name).${app}.enable or false) workstations;
  localShares = lib.filterAttrs (_: s: lib.elem hostName s.hosts) config.features.sync.shares;
  members = lib.unique (lib.concatMap (s: s.hosts) (builtins.attrValues localShares));
  remote = lib.genAttrs (lib.remove hostName members) featuresFor;
  hasAddress = f: (f.easytier.enable or false) && f.easytier.ipv4 != null;
  participating = _: f: (f.sync.enable or false) && hasAddress f;
in {
  features.sync = {
    shares = {
      agy.hosts = enabledHosts "antigravity";
      codex.hosts = enabledHosts "codex";
      dsh.hosts = enabledHosts "dsh";
      minecraft = {
        mode = lib.mkDefault "zstd"; # 无需防误开合并时改为 "direct" 即可切回实时直连同步
        path = lib.mkDefault "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
        hosts = ["lap" "pc" "hjl"];
        ignorePatterns = ["session.lock"];
      };
    };

    peers = lib.mkIf (hasAddress config.features) (lib.mapAttrs (_: f: {
      inherit (f.sync) introducer;
      address = lib.head (lib.splitString "/" f.easytier.ipv4);
    }) (lib.filterAttrs participating remote));
  };
}
