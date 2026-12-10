{
  username,
  hostName,
  ...
}: {
  networking = {
    inherit hostName;
    networkmanager.enable = true;
    # networkmanager.wifi.backend = "iwd";
    nftables.enable = true;
    firewall.enable = true;
  };
  users.users.${username}.extraGroups = ["networkmanager"];

  systemd.services.NetworkManager-wait-online.enable = false;

  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv4.conf.all.forwarding" = 1;
  };
}
