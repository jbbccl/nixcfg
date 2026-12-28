{
  pkgs,
  ...
}: {
  boot = {
    kernelPackages = pkgs.linuxKernel.packages.linux_xanmod;

    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 5;
      };
      efi.efiSysMountPoint = "/boot";
    };
  };

  swapDevices = [
    {
      device = "/swapfile";
      size = 17408;
      priority = 0;
    }
  ];
}
