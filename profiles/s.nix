{lib, ...}: {
  apps.pentest = {
    packages.enable = lib.mkDefault true;
    wireshark.enable = lib.mkDefault true;
    yakit = {
      enable = lib.mkDefault true;
      chromePath = lib.mkDefault "/run/current-system/sw/bin/brave-origin";
    };
  };
}
