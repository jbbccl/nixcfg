self: let
  evaluate = modules: (self.lib.mkSystem "test" ([self.nixosModules.common] ++ modules)).config;
  dev = evaluate [
    self.nixosModules.dev
    {
      features.java.enable = false;
      features.easytier.enable = true;
      features.moonlight.enable = true;
      modules.lang.python.enable = false;
    }
  ];
  legacy = evaluate [
    self.nixosModules.lite
    {
      modules.lang.list = ["go"];
      desktop.base.theme = null;
      desktop.winMgr.niri.mouseAccelSpeed = -0.2;
      desktop.shell._noctalia.enable = false;
      apps.pentest.packages.enable = true;
      apps.toolkits.vm-managers.enable = true;
      apps.services.remote.private = {
        streaming = {
          enable = false;
          sunshine = true;
        };
        easytier = {
          enable = true;
          ipv4 = "192.0.2.1/24";
        };
        vnc = {
          enable = true;
          auto = true;
        };
      };
    }
  ];
  allin = evaluate [
    self.nixosModules.allin
    {
      modules.lang.list = ["rust"];
      features.steam.enable = false;
    }
  ];
  manual = evaluate [
    self.nixosModules.daily
    {
      features.easytier.enable = true;
      features.hmcl.enable = true;
      features.vnc.enable = true;
    }
  ];
  offline = evaluate [{features.hmcl.enable = true; features.vnc.enable = true;}];
  testDeviceId = "H4M26G3-FBSTENC-GL4UBVA-A4UQW3W-QRZK7G7-JJJGLR4-IBJUHTL-IQU3LQB";
  testCert = builtins.toFile "syncthing-test.pem" ''
    # ${testDeviceId}
    -----BEGIN CERTIFICATE-----
    dGVzdA==
    -----END CERTIFICATE-----
  '';
  testKey = builtins.toFile "syncthing-test.key" ''{"data":"ENC[test]","sops":{}}'';
  testPeers = {
    pc = {id = "PA7T43O-M7HCA3I-A2P7Y5Z-E2IS4GO-36CMFE5-AH7CSKN-6EUNQQ2-BPLLHAB"; address = "192.0.2.1";};
    hjl = {id = "ZVEJGE7-HKZW2KZ-HMGGVB5-HFHFKKX-27VMPOJ-TUZ55LV-3RPRNGC-FDPIQQR"; address = "192.0.2.3";};
  };
  mkSync = extra: (self.lib.mkSystem "test" [
    self.nixosModules.common
    {
      fileSystems."/" = {
        device = "/dev/null";
        fsType = "ext4";
      };
      boot.loader.grub.devices = ["nodev"];
      features.easytier.enable = true;
      features.antigravity.enable = true;
      features.codex.enable = true;
      features.dsh.enable = true;
      features.sync = {
        enable = true;
        certFile = testCert;
        keyFile = testKey;
        shares.codex.hosts = ["test" "pc"];
        shares.world = {
          mode = lib.mkDefault "zstd";
          path = "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
          hosts = ["test" "pc" "hjl" "pending"];
          ignorePatterns = ["session.lock"];
        };
      };
    }
    extra
  ]).config;
  sync = mkSync {features.sync.peers = testPeers;};
  directWorld = mkSync {
    features.sync = {
      peers = testPeers;
      shares.world.mode = "direct";
    };
  };
  unpaired = mkSync {};
  badHalf = mkSync {features.sync.keyFile = lib.mkForce "/nonexistent-syncthing.key";};
  badPem = mkSync {features.sync.certFile = lib.mkForce (builtins.toFile "bad.pem" "-----BEGIN CERTIFICATE-----\n");};
  badPath = mkSync {features.sync.shares.world.path = lib.mkForce "../escape";};
  badOverlap = mkSync {
    features.sync.shares.parent = {
      path = "Game/Mite";
      hosts = ["test" "pc"];
    };
  };
  badReserved = mkSync {features.sync.shares.world.path = lib.mkForce ".local/share/easync/foo";};
  badMissingPath = mkSync {features.sync.shares.orphan.hosts = ["test" "pc"];};
  assertionsPass = c: lib.all (a: a.assertion) c.assertions;
  hasPkg = name: c: lib.any (p: lib.getName p == name) c.home-manager.users.${c.core.user.username}.home.packages;
  iso = self.nixosConfigurations.install-iso;
  lap = self.nixosConfigurations.lap.config;
  lapNoCodex = (self.nixosConfigurations.lap.extendModules {modules = [{features.codex.enable = lib.mkForce false;}];}).config;
  inherit (iso.pkgs) lib;
  report = import ./matrix.nix {
    root = self.outPath;
    hosts = {inherit iso;};
    pkgs = iso.pkgs // {writeShellScript = _: text: text;};
  };
  table = report.matrix.program;
in
  assert lib.hasInfix "[features/desktop/wm]" table && !lib.hasInfix "[features/desktop/wm/niri]" table;
  assert lib.hasInfix "[features/development/lang]" table && lib.hasInfix "[features/network/remote]" table;
  assert lib.hasInfix "DESCRIPTION" table && !lib.hasInfix "Whether to enable " table;
  assert dev.features.rust.enable && !dev.modules.lang.java.enable && !dev.features.python.enable;
  assert dev.apps.services.remote.private.streaming.moonlight && !dev.services.sunshine.enable;
  assert !(dev.networking.firewall.interfaces ? easytier0);
  assert !(offline.networking.firewall.interfaces ? easytier0);
  assert lib.sort builtins.lessThan manual.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080 25565];
  assert manual.networking.firewall.interfaces.easytier0.allowedUDPPorts == [25565];
  assert !(lib.elem 25565 manual.networking.firewall.allowedTCPPorts);
  assert !(lib.elem 25565 manual.networking.firewall.allowedUDPPorts);
  assert !dev.services.syncthing.enable && !iso.config.features.sync.enable;
  assert assertionsPass sync && assertionsPass directWorld && assertionsPass unpaired;
  assert !(assertionsPass badHalf) && badHalf.features.sync.deviceId == null;
  assert !(assertionsPass badPem) && !(assertionsPass badPath);
  assert !(assertionsPass badOverlap) && !(assertionsPass badReserved) && !(assertionsPass badMissingPath);
  assert !unpaired.services.syncthing.enable && !(unpaired.networking.firewall.interfaces ? easytier0);
  assert !(unpaired.sops.secrets ? syncthing-key);
  assert sync.features.sync.deviceId == testDeviceId;
  assert sync.features.sync.shares.agy.path == ".gemini/antigravity-cli/conversations" && sync.features.sync.shares.agy.mode == "direct";
  assert sync.features.sync.shares.codex.path == ".codex/sessions" && sync.features.sync.shares.codex.mode == "direct";
  assert sync.features.sync.shares.dsh.path == ".dsh/sessions" && sync.features.sync.shares.dsh.hosts == [];
  assert sync.services.syncthing.enable;
  assert sync.services.syncthing.cert == testCert;
  assert sync.services.syncthing.key == sync.sops.secrets.syncthing-key.path;
  assert sync.sops.secrets.syncthing-key.sopsFile == testKey;
  assert sync.sops.secrets.syncthing-key.format == "binary";
  assert sync.services.syncthing.configDir == "/home/e/.local/state/syncthing";
  assert lib.hasPrefix "${iso.pkgs.coreutils}/bin/mkdir -p " (builtins.head sync.systemd.services.syncthing.serviceConfig.ExecStartPre);
  assert builtins.attrNames sync.services.syncthing.settings.devices == ["hjl" "pc"];
  assert hasPkg "easync" sync && hasPkg "easync" unpaired && !(hasPkg "syncctl" sync);
  assert builtins.attrNames sync.services.syncthing.settings.folders == ["codex" "world"];
  assert sync.services.syncthing.settings.folders.codex.id == "codex";
  assert sync.services.syncthing.settings.folders.codex.path == "/home/e/.codex/sessions";
  assert sync.services.syncthing.settings.folders.codex.devices == ["pc"];
  assert sync.services.syncthing.settings.folders.codex.versioning.type == "staggered";
  assert sync.services.syncthing.settings.folders.world.id == "easync-world";
  assert sync.services.syncthing.settings.folders.world.devices == ["pc" "hjl"];
  assert sync.services.syncthing.settings.folders.world.type == "sendreceive";
  assert sync.services.syncthing.settings.folders.world.path == "/home/e/.local/share/easync/world";
  assert sync.services.syncthing.settings.folders.world.versioning == null;
  assert directWorld.services.syncthing.settings.folders.world.id == "world";
  assert directWorld.services.syncthing.settings.folders.world.path == "/home/e/Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
  assert directWorld.services.syncthing.settings.folders.world.ignorePatterns == ["session.lock"];
  assert directWorld.services.syncthing.settings.folders.world.versioning.type == "staggered";
  assert sync.networking.firewall.interfaces.easytier0.allowedTCPPorts == [22000];
  assert lap.features.easytier.relayTunnel == "lap-tunnel";
  assert builtins.attrNames lap.features.sync.shares == ["agy" "codex" "dsh" "minecraft"];
  assert lap.features.sync.shares.minecraft.mode == "zstd";
  assert assertionsPass lapNoCodex && lapNoCodex.features.sync.shares.codex.path == null;
  assert !(lapNoCodex.services.syncthing.settings.folders ? codex);
  assert legacy.features.go.enable && !legacy.features.rust.enable;
  assert legacy.features.theme.mode == null && legacy.features.niri.mouseAccelSpeed == -0.2;
  assert !legacy.features.noctalia.enable && legacy.desktop.browser.default == "brave-origin";
  assert legacy.features.pentest-packages.enable && !legacy.features.desktop-packages.enable;
  assert legacy.programs.virt-manager.enable && !legacy.services.sunshine.enable;
  assert legacy.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080];
  assert lib.sort builtins.lessThan allin.networking.firewall.interfaces.easytier0.allowedTCPPorts == [25565 47984 47989 47990 48010];
  assert lib.sort builtins.lessThan allin.networking.firewall.interfaces.easytier0.allowedUDPPorts == [25565 47998 47999 48000 48002 48010];
  assert allin.features.rust.enable && !allin.features.java.enable && !allin.features.steam.enable;
  assert dev.features.wm.terminal == [] && dev.features.wm.browser == [] && dev.features.wm.fileManager == [];
  assert legacy.features.wm.terminal == ["kitty"] && legacy.features.wm.browser == ["brave-origin"] && legacy.features.wm.fileManager == ["xdg-terminal-exec" "yazi"];
  assert allin.features.wm.terminal == ["kitty"] && allin.features.wm.browser == ["brave-origin"] && allin.features.wm.fileManager == ["thunar"];
  assert !(iso.config.sops.secrets ? api-key-env);
  iso.pkgs.runCommand "feature-checks" {} "touch $out"
