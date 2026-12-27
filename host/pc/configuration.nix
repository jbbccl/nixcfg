{
  lib,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./driver.nix
    ./boot.nix
    ../common.nix
    ../private-ports.nix
    ../../profile/lite.nix
    ../../profile/daily.nix
    ../../profile/dev.nix
  ];

  services.upower.enable = lib.mkForce false;

  core.host.monitors."DP-1" = {mode = "1920x1080@120.000";};

  programs.git.config.user = {
    name = "jbbccl";
    email = "184189677+jbbccl@users.noreply.github.com";
  };

  modules.services.ssh.enable = true;

  apps = {
    services = {
      ai = {
        antigravity.enable = true;
        codex.enable = true;
        dsh.enable = true;
      };
      remote.private = {
        vnc.enable = true;
        streaming = {
          moonlight = true;
          sunshine = true;
        };
        easytier = {
          enable = true;
          ipv4 = "10.144.144.1/24";
          peerSecrets = ["peer_lap"];
          relayTunnel = "sh-tunnel"; # 同步加密域名后改 "pc-tunnel"
        };
      };
    };

    game = {
      wine.enable = true;
      hmcl.enable = true;
      steam.enable = true;
      linuwowo.enable = true;
      gamepad.enable = true;
    };
  };
}
