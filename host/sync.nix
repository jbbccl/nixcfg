{config, hostName, lib, self, ...}: let
  members = lib.unique (lib.concatMap (s: s.hosts) (builtins.attrValues config.features.sync.shares));
  remote = lib.genAttrs (lib.remove hostName members) (name: self.nixosConfigurations.${name}.config.features);
  hasAddress = f: (f.easytier.enable or false) && f.easytier.ipv4 != null;
  paired = _: f: f.sync.enable && f.sync.deviceId != null && hasAddress f;
in {
  features.sync = {
    shares.minecraft = {
      path = lib.mkDefault "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
      hosts = ["lap" "pc" "hjl"];
      ignorePatterns = ["session.lock"];
    };

    peers = lib.mkIf (hasAddress config.features) (lib.mapAttrs (_: f: {
      id = f.sync.deviceId;
      address = lib.head (lib.splitString "/" f.easytier.ipv4);
    }) (lib.filterAttrs paired remote));
  };
}
