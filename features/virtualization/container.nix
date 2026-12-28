{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.container;
in {
  options.features.container.enable = lib.mkEnableOption "containers (podman + distrobox)";

  config = lib.mkIf cfg.enable {
    virtualisation = {
      # 短名 (nginx / redis) 直接补全到 docker.io
      containers.registries.settings."unqualified-search-registries" = ["docker.io"];
      podman = {
        enable = true;
        dockerCompat = true;
        defaultNetwork.settings.dns_enabled = true;
      };
    };

    networking.firewall.extraForwardRules = ''
      iifname "podman*" accept
    '';

    systemd.services."user@".serviceConfig.Delegate = "cpu cpuset io memory pids";

    users.users.${username}.extraGroups = ["podman"];

    environment.systemPackages = with pkgs; [
      distrobox
      podman-compose
    ];
  };
}
