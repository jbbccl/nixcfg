{
  pkgs,
  username,
  lib,
  config,
  ...
}: let
  cfg = config.features.pentest-packages;
  # bgp.tools 插件在当前网络下会触发 DNS wildcard 拦截导致 amass_engine 启动失败
  amass = pkgs.amass.overrideAttrs (old: {
    postPatch =
      (old.postPatch or "")
      + ''
        grep -q 'bgptools.NewBGPTools' engine/plugins/load.go
        sed -i '/"github.com\/owasp-amass\/amass\/v5\/engine\/plugins\/whois\/bgptools"/d' engine/plugins/load.go
        sed -i '/bgptools.NewBGPTools,/d' engine/plugins/load.go
      '';
  });
in {
  options.features.pentest-packages.enable = lib.mkEnableOption "pentest CLI tool packages";

  config = lib.mkIf cfg.enable {
    home-manager.users.${username}.home.packages = with pkgs; [
      socat
      dig
      nmap
      traceroute
      subfinder
      amass
      assetfinder
      dnsx
      httpx
      nuclei
      ffuf
      katana
      sqlmap
      dirsearch
      hashcat
      thc-hydra
      fscan
      android-tools
      apktool
      apksigner
      jadx
      metasploit
      foremost
      binwalk
      xxd
    ];
  };
}
