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
  assert legacy.features.go.enable && !legacy.features.rust.enable;
  assert legacy.features.theme.mode == null && legacy.features.niri.mouseAccelSpeed == -0.2;
  assert !legacy.features.noctalia.enable && legacy.desktop.browser.default == "brave-origin";
  assert legacy.features.pentest-packages.enable && !legacy.features.desktop-packages.enable;
  assert legacy.programs.virt-manager.enable && !legacy.services.sunshine.enable;
  assert legacy.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080];
  assert allin.features.rust.enable && !allin.features.java.enable && !allin.features.steam.enable;
  assert dev.features.wm.terminal == [] && dev.features.wm.browser == [] && dev.features.wm.fileManager == [];
  assert legacy.features.wm.terminal == ["kitty"] && legacy.features.wm.browser == ["brave-origin"] && legacy.features.wm.fileManager == ["xdg-terminal-exec" "yazi"];
  assert allin.features.wm.terminal == ["kitty"] && allin.features.wm.browser == ["brave-origin"] && allin.features.wm.fileManager == ["thunar"];
  assert !(iso.config.sops.secrets ? api-key-env);
  iso.pkgs.runCommand "feature-checks" {} "touch $out"
