{config, lib, ...}: let
  inherit (config.features) easytier vnc;
in {
  # 手动启动的游戏服务和 noVNC，自动启动的 noVNC 由 vnc.nix 放行。
  networking.firewall.interfaces.easytier0 = lib.mkIf easytier.enable {
    allowedTCPPorts = [25565] ++ lib.optional (vnc.enable && !vnc.auto) 6080;
    allowedUDPPorts = [25565];
  };
}
