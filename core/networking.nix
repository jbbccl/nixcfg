{
  config,
  lib,
  username,
  hostName,
  ...
}: {
  networking = {
    inherit hostName;
    networkmanager.enable = true;
    nftables.enable = true;
    firewall = {
      enable = true;
      filterForward = true;
    };
  };
  users.users.${username}.extraGroups = ["networkmanager"];

  systemd.services.NetworkManager-wait-online.enable = false;

  # 仅在存在实际转发规则的模块启用时开启 IPv4 转发，避免无条件全局转发与 sysctl uniq 重复定义冲突
  boot.kernel.sysctl."net.ipv4.ip_forward" =
    lib.mkIf (config.networking.firewall.extraForwardRules != "") (lib.mkDefault 1);
}
