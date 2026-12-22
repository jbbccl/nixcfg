{
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../desktop.nix
    ../daily.nix
  ];

  services.upower.enable = lib.mkForce false;

  core.host.monitors."DP-1" = {mode = "1920x1080@120.000";};

  modules = {
    lang.list = ["c-cpp" "javascript" "python" "rust" "go" "java"];
    services.ssh.enable = true;
    shells.zsh.enable = true;
    # virtual = {
    #   container.enable = true;
    #   kvm.enable = true;
    #   waydroid.enable = true;
    # };
  };

  apps = {
    # toolkits.vm-managers.enable = true;

    services = {
      ai = {
        pi.enable = true;
        dsh.enable = true;
        antigravity.enable = true;
      };
      # k8s = {
      #   k3s.enable = true;
      #   kind.enable = true;
      # };
      remote.private = {
        vnc.enable = true;
        # vnc.auto = true;
        streaming = {
          enable = true;
          moonlight = true;
          sunshine = true;
        };
        easytier = {
          enable = true;
          ipv4 = "10.144.144.1/24";
          relayDomain = "app.bigdogbarks.top";
        };
      };
    };

    # pentest = {
    #   packages.enable = true;
    #   wireshark.enable = true;
    #   yakit = {
    #     enable = true;
    #     chromePath = "/run/current-system/sw/bin/brave-origin";
    #   };
    # };

    game = {
      wine.enable = true;
      hmcl.enable = true;
      linuwowo.enable = true;
      gamepad.enable = true;
      steam.enable = true;
    };
  };
}
