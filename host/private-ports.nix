{config, lib, ...}: let
  remote = config.apps.services.remote.private;
in {
  # 手动启动的游戏服务和 noVNC，自动启动的 noVNC 由 vnc.nix 放行。
  networking.firewall.interfaces.easytier0 = lib.mkIf remote.easytier.enable {
    allowedTCPPorts = [25565] ++ lib.optional (remote.vnc.enable && !remote.vnc.auto) 6080;
    allowedUDPPorts = [25565];
  };
}
