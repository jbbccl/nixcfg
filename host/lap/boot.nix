{
  config,
  pkgs,
  ...
}: {
  boot = {
    kernelPackages = pkgs.linuxKernel.packages.linux_zen;
    kernel.sysctl = {
      "kernel.perf_event_paranoid" = 0;
    };
    kernelParams = [
      # Xe_LP (RPL) 跑 Windows 客机需显式开启 CCS
      "i915.xelp_enable_ccs=1"
      "kvm.ignore_msrs=1"
      "fbcon=font:TER16x32"
    ];

    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 5;
      };
      timeout = 1;
      efi.efiSysMountPoint = "/boot/efi";
    };
  };

  fileSystems = {
    "/home/unsafe" = {
      device = "/dev/disk/by-uuid/ea5a05c7-0aac-4a8f-9544-88bf8ba2fa33";
      fsType = "btrfs";
      options = [
        "compress=zstd"
        "noatime"
        "subvol=@VM"
        "discard=async"
        "nofail"
      ];
    };
    "/home/VMS" = {
      device = "/dev/disk/by-uuid/a2a06942-a7ba-40a6-acf9-c2811caff238";
      fsType = "xfs";
      options = [
        "noatime"
        "discard"
        "nofail"
      ];
    };
  };
}
