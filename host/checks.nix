self: let
  evaluate = modules: (self.lib.mkSystem "test" ([self.nixosModules.common] ++ modules)).config;
  dev = evaluate [
    self.nixosModules.dev
    {
      modules.lang.java.enable = false;
      apps.services.remote.private.easytier.enable = true;
      apps.services.remote.private.streaming.moonlight = true;
    }
  ];
  legacy = evaluate [
    {
      modules.lang.list = ["go"];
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
  iso = self.nixosConfigurations.install-iso;
in
  assert dev.modules.lang.rust.enable && !dev.modules.lang.java.enable;
  assert dev.apps.services.remote.private.streaming.enable && !dev.services.sunshine.enable;
  assert !(dev.networking.firewall.interfaces ? easytier0);
  assert legacy.modules.lang.go.enable && !legacy.modules.lang.rust.enable;
  assert legacy.programs.virt-manager.enable && !legacy.services.sunshine.enable;
  assert legacy.networking.firewall.interfaces.easytier0.allowedTCPPorts == [6080];
  assert !(iso.config.sops.secrets ? api-key-env);
  iso.pkgs.runCommand "feature-checks" {} "touch $out"
