self: let
  evaluate = modules: (self.lib.mkSystem "test" ([self.nixosModules.common] ++ modules)).config;
  dev = evaluate [
    self.nixosModules.dev
    {
      features.java.enable = false;
      features.easytier.enable = true;
      features.moonlight.enable = true;
      features.python.enable = false;
    }
  ];
  lite = evaluate [
    self.nixosModules.lite
    {
      features.go.enable = true;
      features.theme.mode = null;
      features.niri.mouseAccelSpeed = -0.2;
      features.noctalia.enable = false;
      features.pentest-packages.enable = true;
      programs.virt-manager.enable = true;
      features = {
        sunshine.enable = false;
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
      features.java.enable = false;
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
  offline = evaluate [{
    features.hmcl.enable = true;
    features.vnc.enable = true;
    features.codex.enable = true;
    features.apiKeyEnv.enable = false;
  }];
  noSecrets = evaluate [{
    fileSystems."/" = {device = "/dev/null"; fsType = "ext4";};
    boot.loader.grub.devices = ["nodev"];
    core.user.username = "testuser";
    features.mihomo.enable = true;
    features.easytier = {
      enable = true;
      relayTunnel = "missing-tunnel";
    };
    features.cloudflared.enable = true;
    features.ssh.enable = true;
    features.codex.enable = true;
  }];
  noSecretsDeclared = evaluate [{
    fileSystems."/" = {device = "/dev/null"; fsType = "ext4";};
    boot.loader.grub.devices = ["nodev"];
    core.user.username = "testuser";
    secrets.ignoreMissing = true;
    features.mihomo.enable = true;
    features.easytier = {
      enable = true;
      relayTunnel = "missing-tunnel";
    };
    features.cloudflared.enable = true;
    features.ssh.enable = true;
    features.codex.enable = true;
  }];
  testPeers = {
    pc = "192.0.2.1";
    hjl = "192.0.2.3";
    unrelated = "192.0.2.4";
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
        shares.codex.hosts = ["test" "pc"];
        shares.world = {
          path = "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
          hosts = ["test" "pc" "hjl" "pending"];
          ignorePatterns = ["session.lock"];
        };
      };
    }
    extra
  ]).config;
  sync = mkSync {features.sync.peers = testPeers;};
  unpaired = mkSync {};
  empty = mkSync {features.sync.shares = lib.mkForce {};};
  badPath = mkSync {features.sync.shares.world.path = lib.mkForce "../escape";};
  badOverlap = mkSync {features.sync.shares.parent = {path = "Game/Mite"; hosts = ["test" "pc"];};};
  badReserved = mkSync {features.sync.shares.world.path = lib.mkForce ".local/state/easync/foo";};
  badMissingPath = mkSync {features.sync.shares.orphan.hosts = ["test" "pc"];};
  mkPerHost = name: (self.lib.mkSystem name [
    self.nixosModules.common
    ({hostName, ...}: {
      fileSystems."/" = {device = "/dev/null"; fsType = "ext4";};
      boot.loader.grub.devices = ["nodev"];
      features.sync = {
        enable = true;
        peers = testPeers;
        shares.world = {
          path = {test = "Games/saves/my-world"; pc = "Game/Mite/saves/float copy"; hjl = ".minecraft/saves/world";}.${hostName} or null;
          hosts = ["test" "pc" "hjl"];
        };
      };
    })
  ]).config;
  perHostTest = mkPerHost "test";
  perHostPc = mkPerHost "pc";
  perHostHjl = mkPerHost "hjl";
  perHostOther = mkPerHost "other";
  assertionsPass = c: lib.all (a: a.assertion) c.assertions;
  hasPkg = name: c: lib.any (p: lib.getName p == name) c.home-manager.users.${c.core.user.username}.home.packages;
  iso = self.nixosConfigurations.install-iso;
  lap = self.nixosConfigurations.lap.config;
  lapUser = lap.home-manager.users.${lap.core.user.username};
  ludusavi = builtins.fromJSON lapUser.xdg.configFile."ludusavi/config.yaml".text;
  backups = "${lapUser.home.homeDirectory}/.local/share/ludusavi/backups";
  lapNoApps = (self.nixosConfigurations.lap.extendModules {
    modules = [{
      features.codex.enable = lib.mkForce false;
      features.hmcl.enable = lib.mkForce false;
    }];
  }).config;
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
  assert dev.features.rust.enable && !dev.features.java.enable && !dev.features.python.enable;
  assert dev.features.moonlight.enable && !dev.services.sunshine.enable;
  assert !(dev.networking.firewall.interfaces ? easytier0);
  assert !(offline.networking.firewall.interfaces ? easytier0);
  assert lib.sort builtins.lessThan manual.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080 25565];
  assert manual.networking.firewall.interfaces.easytier0.allowedUDPPorts == [25565];
  assert !(lib.elem 25565 manual.networking.firewall.allowedTCPPorts);
  assert !(lib.elem 25565 manual.networking.firewall.allowedUDPPorts);
  assert !dev.services.syncthing.enable && !iso.config.features.sync.enable;
  assert assertionsPass sync && assertionsPass unpaired;
  assert !(assertionsPass badPath);
  assert !(assertionsPass badOverlap) && !(assertionsPass badReserved) && !(assertionsPass badMissingPath);
  assert assertionsPass perHostTest && perHostTest.features.sync.shares.world.path == "Games/saves/my-world";
  assert assertionsPass perHostPc && perHostPc.features.sync.shares.world.path == "Game/Mite/saves/float copy";
  assert assertionsPass perHostHjl && perHostHjl.features.sync.shares.world.path == ".minecraft/saves/world";
  assert assertionsPass perHostOther && perHostOther.features.sync.shares.world.path == null;
  assert unpaired.services.syncthing.enable && unpaired.systemd.services.syncthing.serviceConfig.IPAddressAllow == ["localhost"];
  assert !empty.services.syncthing.enable && !(empty.networking.firewall.interfaces ? easytier0);
  assert !(unpaired.sops.secrets ? syncthing-key);
  assert sync.features.sync.shares.agy.path == ".gemini/antigravity-cli/conversations" && lib.elem "*-shm" sync.features.sync.shares.agy.ignorePatterns;
  assert sync.features.sync.shares.agy-annotations.path == ".gemini/antigravity-cli/annotations";
  assert sync.features.sync.shares.codex.path == ".codex/sessions";
  assert hasPkg "codex-wrapped" offline && !(offline.sops.secrets ? api-key-env);
  assert sync.features.sync.shares.dsh.path == ".dsh/sessions" && sync.features.sync.shares.dsh.hosts == [];
  assert sync.services.syncthing.enable;
  assert sync.services.syncthing.cert == null && sync.services.syncthing.key == null;
  assert !sync.services.syncthing.overrideDevices && !sync.services.syncthing.overrideFolders;
  assert sync.systemd.services.syncthing.serviceConfig.IPAddressAllow == ["localhost" "192.0.2.3" "192.0.2.1"];
  assert lib.hasInfix "/bin/eznc _configure" sync.systemd.services.syncthing-init.postStart;
  assert lib.hasInfix "/bin/eznc _watch" sync.systemd.services.syncthing-autopair.serviceConfig.ExecStart;
  assert sync.systemd.services ? syncthing-autopair && sync.systemd.services ? syncthing-autopair-resume;
  assert !(unpaired.systemd.services ? syncthing-autopair);
  assert sync.networking.networkmanager.dispatcherScripts != [];
  assert sync.services.syncthing.configDir == "/home/e/.local/state/syncthing";
  assert hasPkg "eznc" sync && hasPkg "eznc" unpaired && !(hasPkg "syncctl" sync);
  assert sync.features.sync.shares.world.ignorePatterns == ["session.lock"];
  assert lap.features.sync.peers == {hjl = "10.144.144.3"; pc = "10.144.144.1";};
  assert sync.networking.firewall.interfaces.easytier0.allowedTCPPorts == [22000];
  assert lap.features.easytier.relayTunnel == "lap-tunnel";
  assert lap.features.mihomo.multiInterface && lap.systemd.services ? mihomo-ifaces && lap.systemd.services.mihomo.environment.SAFE_PATHS == "/run/mihomo-ifaces";
  assert lib.hasInfix "Net_Ifaces:" lap.sops.templates."mihomo-config.yaml".content;
  assert !manual.features.mihomo.multiInterface && !(manual.systemd.services ? mihomo-ifaces) && !(manual.systemd.services.mihomo.environment ? SAFE_PATHS);
  assert !(lib.hasInfix "Net_Ifaces:" manual.sops.templates."mihomo-config.yaml".content);
  assert builtins.attrNames lap.features.sync.shares == ["agy" "agy-annotations" "codex" "dsh" "ludusavi" "minecraft"];
  assert hasPkg "ludusavi" lap && hasPkg "ludu" lap;
  assert lap.features.sync.shares.ludusavi.hosts == ["lap" "pc"];
  assert lap.features.sync.shares.ludusavi.path == ".local/share/ludusavi/backups";
  assert ludusavi.backup.path == "${backups}/lap" && ludusavi.restore.path == ludusavi.backup.path;
  assert lap.features.sync.shares.minecraft.path == "Game/Mite/.minecraft/MITE/saves/1.6.4/float copy";
  assert lap.features.sync.shares.minecraft.ignorePatterns == ["session.lock"];
  assert lap.features.sync.shares.minecraft.hosts == ["lap" "pc" "hjl"];
  assert assertionsPass lapNoApps && lib.all (id:
    lapNoApps.features.sync.shares.${id}.path == null
    && !(lib.elem "lap" lapNoApps.features.sync.shares.${id}.hosts)
  ) ["codex" "minecraft"];
  assert lite.features.go.enable && !lite.features.rust.enable;
  assert lite.features.theme.mode == null && lite.features.niri.mouseAccelSpeed == -0.2;
  assert !lite.features.noctalia.enable && lite.features.browser.default == "brave-origin";
  assert !(lite.xdg.mime.defaultApplications ? "text/plain");
  assert manual.features.editor.default == "winc" && !manual.features.zed.enable && manual.xdg.mime.defaultApplications."text/plain" == "winc.desktop";
  assert !(lapUser.xdg.configFile ? "winc/config.json") && lapUser.xdg.configFile ? "winc/themes/catppuccin-macchiato.json" && lapUser.home.activation ? wincMutableConfig;
  assert lite.features.pentest-packages.enable && !lite.features.desktop-packages.enable;
  assert lite.programs.virt-manager.enable && !lite.services.sunshine.enable;
  assert lite.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080];
  assert lib.sort builtins.lessThan allin.networking.firewall.interfaces.easytier0.allowedTCPPorts == [25565 47984 47989 47990 48010];
  assert lib.sort builtins.lessThan allin.networking.firewall.interfaces.easytier0.allowedUDPPorts == [25565 47998 47999 48000 48002 48010];
  assert allin.features.rust.enable && !allin.features.java.enable && !allin.features.steam.enable;
  assert dev.features.wm.terminal == [] && dev.features.wm.browser == [] && dev.features.wm.fileManager == [];
  assert lite.features.wm.terminal == ["kitty"] && lite.features.wm.browser == ["brave-origin"] && lite.features.wm.fileManager == ["xdg-terminal-exec" "yazi"];
  assert allin.features.wm.terminal == ["kitty"] && allin.features.wm.browser == ["brave-origin"] && allin.features.wm.fileManager == ["thunar"];
  assert !(iso.config.sops.secrets ? api-key-env);
  assert assertionsPass noSecrets && noSecrets.sops.secrets == {};
  assert !noSecrets.services.mihomo.enable && !noSecrets.services.easytier.enable && !noSecrets.services.cloudflared.enable;
  assert hasPkg "sshs" noSecrets && hasPkg "codex-wrapped" noSecrets && builtins.length noSecrets.warnings == 5;
  assert builtins.sort builtins.lessThan (builtins.attrNames noSecretsDeclared.sops.secrets) == [
    "airports/01"
    "airports/02"
    "api-key-env"
    "cloudflared-missing-tunnel"
    "easytier/network_name"
    "easytier/network_secret"
    "github"
  ];
  iso.pkgs.runCommand "feature-checks" {} "touch $out"
