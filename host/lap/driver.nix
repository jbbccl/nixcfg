{
  pkgs,
  ...
}: {
  services.thermald.enable = true; # 温控
  hardware.graphics.extraPackages = with pkgs; [
    intel-media-driver
  ];
}
