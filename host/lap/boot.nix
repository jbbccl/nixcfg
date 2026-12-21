{
  config,
  pkgs,
  ...
}: {
  boot = {
    # kernelPackages = pkgs.stable.linuxPackages_zen;
    kernelPackages = pkgs.linuxKernel.packages.linux_zen;
    # kernelPackages = pkgs.linuxKernel.packages.linux_xanmod;
    extraModulePackages = [pkgs.i915-sriov];
    supportedFilesystems = ["ntfs"];
    kernel.sysctl = {
      "kernel.perf_event_paranoid" = 0;
    };
    kernelParams = [
      "intel_iommu=on"
      "iommu=pt"
      "i915.enable_guc=3"
      "i915.max_vfs=7"
      # Xe_LP (RPL) 跑 Windows 客机需显式开启 CCS
      "i915.xelp_enable_ccs=1"
      "module_blacklist=xe"
      "kvm.ignore_msrs=1"
      "fbcon=font:TER16x32"
    ];

    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 5;
      };
      timeout = 1;
      efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot/efi";
      };
      # grub = {
      # 	efiSupport = true;
      # 	#efiInstallAsRemovable = true; # 如果 canTouchEfiVariables不能用
      # 	device = "nodev";
      # };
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

  # 压缩内存优先于 13G 磁盘 swap
  zramSwap = {
    enable = true;
    priority = 10;
  };
}
