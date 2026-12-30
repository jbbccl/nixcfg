{
  pkgs,
  username,
  ...
}: {
  boot.initrd.kernelModules = ["amdgpu"];

  users.users.${username}.extraGroups = ["video"];

  hardware.graphics.extraPackages = with pkgs; [
    rocmPackages.clr
    rocmPackages.clr.icd # AMD OpenCL (Navi 24 / RX 6500 XT)
    (lib.lowPrio pocl) # CPU OpenCL 兜底，重复的 CL 头文件优先用 CLR 的
  ];
  programs.nix-ld.libraries = with pkgs; [
    libdrm
    numactl
    elfutils
    ncurses
  ];
  environment.systemPackages = with pkgs; [
    vulkan-tools
  ];
  # gfx1034 (Navi 24) 不在 ROCm 官方支持矩阵, 按 gfx1030 跑
  environment.variables.HSA_OVERRIDE_GFX_VERSION = "10.3.0";
  systemd.tmpfiles.rules = [
    "d /opt 0755 root root -"
    "L+ /opt/rocm - - - - ${pkgs.rocmPackages.clr}"
    "L+ /opt/amdgpu - - - - ${pkgs.libdrm}"
  ];
}
