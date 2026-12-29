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
  withSync = name: paired: (self.lib.mkSystem name [
    self.nixosModules.common
    {
      features.easytier.enable = true;
      features.codex.enable = name == "test";
      features.dsh.enable = name == "test";
      features.sync = {
        enable = true;
        deviceId = "${name}-device";
        peers = lib.optionalAttrs paired {
          test = {id = "test-device"; address = "192.0.2.2";};
          pc = {id = "pc-device"; address = "192.0.2.1";};
          cache = {id = "cache-device"; address = "192.0.2.3";};
        };
        shares.codex.hosts = ["test" "pc"];
        shares.world = {
          hosts = ["test" "pc" "pending"];
          storeOnly = ["cache"];
        } // lib.optionalAttrs (name == "test") {
          type = "snapshot";
          path = "Games/world";
        };
      };
    }
  ]).config;
  sync = withSync "test" true;
  cache = withSync "cache" true;
  unpaired = withSync "test" false;
  hasSyncctl = c: lib.any (p: lib.getName p == "syncctl") c.home-manager.users.${c.core.user.username}.home.packages;
  iso = self.nixosConfigurations.install-iso;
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
  assert !unpaired.services.syncthing.enable && !(unpaired.networking.firewall.interfaces ? easytier0);
  assert !(unpaired.sops.secrets ? syncthing-key);
  assert lib.hasSuffix "-syncthing-test.pem" sync.services.syncthing.cert;
  assert sync.services.syncthing.key == sync.sops.secrets.syncthing-key.path;
  assert sync.sops.secrets.syncthing-key.sopsFile == "${sync.secrets.path}/syncthing-test.key";
  assert sync.sops.secrets.syncthing-key.format == "binary";
  assert builtins.attrNames sync.services.syncthing.settings.devices == ["cache" "pc"];
  assert sync.features.sync.shares.codex.path == ".codex/sessions";
  assert sync.features.sync.shares.dsh.path == ".dsh/sessions" && sync.features.sync.shares.dsh.hosts == [];
  assert hasSyncctl unpaired && !hasSyncctl cache;
  assert builtins.attrNames sync.services.syncthing.settings.folders == ["codex" "world"];
  assert sync.services.syncthing.settings.folders.codex.devices == ["pc"];
  assert sync.services.syncthing.settings.folders.world.devices == ["pc" "cache"];
  assert sync.services.syncthing.settings.folders.world.type == "sendreceive";
  assert builtins.attrNames cache.services.syncthing.settings.folders == ["world"];
  assert cache.services.syncthing.settings.folders.world.devices == ["test" "pc"];
  assert cache.services.syncthing.settings.folders.world.type == "receiveonly";
  assert lib.hasSuffix "/.local/share/syncctl/world" sync.services.syncthing.settings.folders.world.path;
  assert sync.networking.firewall.interfaces.easytier0.allowedTCPPorts == [22000];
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
