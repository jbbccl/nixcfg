{
  username,
  hostName,
  ...
}: {
  networking = {
    inherit hostName;
    networkmanager.enable = true;
    nftables.enable = true;
    firewall.enable = true;
  };
  users.users.${username}.extraGroups = ["networkmanager"];

  systemd.services.NetworkManager-wait-online.enable = false;

  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
}
