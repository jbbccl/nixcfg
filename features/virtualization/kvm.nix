{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.kvm;
in {
  options.features.kvm.enable = lib.mkEnableOption "KVM virtualization (libvirtd)";

  config = lib.mkIf cfg.enable {
    virtualisation.libvirtd = {
      enable = true;
      onShutdown = "suspend";
      shutdownTimeout = 15;
      qemu = {
        package = pkgs.qemu_kvm;
        vhostUserPackages = [pkgs.virtiofsd];
      };
    };

    # 该单元来自 libvirt 自带 unit, 默认 TimeoutStopSec=0(无限), 再兜一层
    systemd.services.libvirt-guests.serviceConfig.TimeoutStopSec = lib.mkForce "25s";

    systemd.services.libvirtd = {
      wantedBy = lib.mkForce [];
      postStart = ''
        ${pkgs.libvirt}/bin/virsh net-start default 2>/dev/null || true
      '';
    };

    networking.firewall = {
      trustedInterfaces = ["virbr0"];
      extraForwardRules = ''
        iifname "virbr0" accept
      '';
    };

    users.users.${username}.extraGroups = ["libvirtd" "kvm"];

    security.pam.loginLimits = [
      {
        domain = username;
        type = "-";
        item = "memlock";
        value = "unlimited";
      }
    ];
  };
}
