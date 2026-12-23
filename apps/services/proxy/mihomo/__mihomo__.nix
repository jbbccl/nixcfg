{
  config,
  pkgs,
  lib,
  ...
}: let
  cfg = config.apps.services.proxy.mihomo;
  airports = import ../airports.nix {inherit config lib;};
  template = builtins.readFile ./config.yaml;
in {
  options.apps.services.proxy.mihomo.enable = lib.mkEnableOption "mihomo proxy, rm -rf /var/lib/private/mihomo/rules";

  config = lib.mkIf cfg.enable {
    sops.secrets = airports.secrets;

    sops.templates."mihomo-config.yaml" = {
      owner = "root";
      group = "root";
      mode = "0400";
      content = airports.substitute template;
      restartUnits = ["mihomo.service"];
    };

    services.mihomo = {
      enable = true;
      configFile = config.sops.templates."mihomo-config.yaml".path;
      webui = pkgs.metacubexd;
      tunMode = true;
    };
    networking.firewall.trustedInterfaces = ["Meta"];

    systemd.services.mihomo = {
      # 启动时 Wi-Fi 可能还没有 IPv6 地址，仍需建立双栈 TUN。
      environment.SKIP_SYSTEM_IPV6_CHECK = "1";
      after = lib.mkForce ["network.target"];
      requires = lib.mkForce [];
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "3s";
      };
    };
  };
}
