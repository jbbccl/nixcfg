# host/install-iso/configuration.nix — offline installer ISO with desktop-lite
#
# Build: nix build .#nixosConfigurations.install-iso.config.system.build.isoImage
# Usage: dd to USB → boot → tuigreet login → niri → partitionmanager → install
# 安装步骤: ISO 内 /etc/nixos/INSTALL.txt
{
  self,
  inputs,
  pkgs,
  ...
}: {
  imports = [
    "${inputs.nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-base.nix"
    ../common.nix
    ../../profile/lite.nix
  ];

  # 有意为之: hm 在开机激活阶段执行, 确保 systemd --user 读取 environment.d 前文件已就绪
  home-manager.startAsUserService = false;

  core.user.username = "nixos";

  apps.services.ai.apiKeyEnv.enable = false;
  apps.services.ai.opencode.enable = true;
  apps.toolkits.disk.enable = true;

  environment.systemPackages = with pkgs; [
    (import inputs.nixpkgs-stable {
      system = pkgs.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    }).flclash
  ];

  environment.etc."nixos/flake".source = self;
  environment.etc."nixos/INSTALL.txt".text = ''
    mount /dev/xx /mnt
    cp -r /etc/nixos/flake /mnt/etc/nixos
    nixos-generate-config --root /mnt
    cp /mnt/etc/nixos/hardware-configuration.nix /mnt/etc/nixos/host/lap/
    nixos-install --no-root-passwd --flake /mnt/etc/nixos#lap --root /mnt
  '';
}
