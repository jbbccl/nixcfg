{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.modules.virtual.container;
in {
  options.modules.virtual.container.enable = lib.mkEnableOption "containers (podman + distrobox)";

  config = lib.mkIf cfg.enable {
    virtualisation = {
      containers.enable = true;
      # 短名 (nginx / redis) 直接补全到 docker.io
      containers.registries.settings."unqualified-search-registries" = ["docker.io"];
      podman = {
        enable = true;
        dockerCompat = true;
        defaultNetwork.settings.dns_enabled = true;
      };
    };

    systemd.services."user@".serviceConfig.Delegate = "cpu cpuset io memory pids";

    users.users.${username}.extraGroups = ["podman"];

    environment.systemPackages = with pkgs; [
      podman
      distrobox
      podman-compose
    ];
  };
}
