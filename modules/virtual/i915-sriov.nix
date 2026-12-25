{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.modules.virtual.i915-sriov;
  version = "2026.11.26";
  kernel = config.boot.kernelPackages.kernel;

  i915Sriov = config.boot.kernelPackages.stdenv.mkDerivation {
    name = "i915-sriov-module-${version}-${kernel.version}";
    inherit version;

    src = pkgs.fetchFromGitHub {
      owner = "strongtz";
      repo = "i915-sriov-dkms";
      tag = version;
      hash = "sha256-5Vq2Lwp6EngTvyIxzft7LJvwe759fzMC0mmhpu5vP3Y=";
    };

    # strongtz/i915-sriov-dkms#527: 禁止 VF GGTT 落入低端 mappable aperture (256 MiB)，避免 PF DPT pin 报 ENOSPC
    postPatch = ''
      substituteInPlace drivers/gpu/drm/i915/gt/iov/intel_iov_provisioning.c \
        --replace-fail 'ggtt->pin_bias' 'max_t(u64, ggtt->pin_bias, ggtt->mappable_end)'
    '';

    hardeningDisable = ["pic" "format"];
    nativeBuildInputs = kernel.moduleBuildDependencies;

    buildPhase = ''
      make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
        M=$PWD \
        drivers/gpu/drm/i915/i915.ko \
        compat/intel_sriov_compat.ko -j$NIX_BUILD_CORES
    '';

    installPhase = ''
      install -D drivers/gpu/drm/i915/i915.ko \
        $out/lib/modules/${kernel.modDirVersion}/updates/drivers/gpu/drm/i915/i915.ko
      install -D compat/intel_sriov_compat.ko \
        $out/lib/modules/${kernel.modDirVersion}/updates/compat/gpu/drm/i915/intel_sriov_compat.ko
    '';

    # nixpkgs 26.11+ 要求外部内核模块旁带 .ko.cer 签名文件
    postFixup = lib.optionalString (pkgs.buildPackages ? kmodigest) ''
      find $out/lib/modules -name '*.ko' -exec ${lib.getExe pkgs.buildPackages.kmodigest} {} \;
    '';

    meta = {
      platforms = ["x86_64-linux"];
      description = "Intel i915 driver patched with SR-IOV vGPU functionality";
      homepage = "https://github.com/strongtz/i915-sriov-dkms";
    };
  };
in {
  options.modules.virtual.i915-sriov.enable = lib.mkEnableOption "Intel i915 SR-IOV vGPU kernel module";

  config = lib.mkIf cfg.enable {
    boot.extraModulePackages = [i915Sriov];
    boot.kernelParams = [
      "intel_iommu=on"
      "iommu=pt"
      "i915.enable_guc=3"
      "i915.max_vfs=7"
      "module_blacklist=xe"
    ];
  };
}
