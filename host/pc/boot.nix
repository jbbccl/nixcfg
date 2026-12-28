{
  pkgs,
  ...
}: {
  boot = {
    kernelPackages = pkgs.linuxKernel.packages.linux_zen;
    kernel.sysctl = {
      "kernel.perf_event_paranoid" = 0;
    };
    kernelParams = [
      "quiet"
      "systemd.show_status=0"
      "8250.nr_uarts=4"
    ];

    loader = {
      efi.efiSysMountPoint = "/boot/efi";
      grub = {
        efiSupport = true;
        useOSProber = true;
        configurationLimit = 5;
        mirroredBoots = [
          {
            path = "/boot";
            devices = ["nodev"];
            efiSysMountPoint = "/boot/efi";
            efiBootloaderId = "NixOS-xfs";
          }
        ];
      };
    };
  };

  fileSystems = {
    "/home/backup" = {
      device = "/dev/disk/by-uuid/BE0C1FAE4B33B9A6";
      fsType = "ntfs";
      noCheck = true;
      options = [
        "nofail"
        "x-systemd.automount"
        "x-systemd.device-timeout=10s"
      ];
    };
    "/home/unsafe" = {
      device = "/dev/disk/by-uuid/4C1C7F941C7F7832";
      fsType = "ntfs";
      noCheck = true;
      options = [
        "nofail"
        "x-systemd.automount"
        "x-systemd.device-timeout=10s"
      ];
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
