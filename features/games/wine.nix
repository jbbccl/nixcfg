{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features.wine;
in {
  options.features.wine = {
    enable = lib.mkEnableOption "wine (wayland) + proton (umu)";

    package = lib.mkOption {
      type = lib.types.package;
      # pkgs.wineWow64Packages.stagingFull
      default = pkgs.wineWow64Packages.waylandFull;
      description = "wine package variant";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      cfg.package
      winetricks
      umu-launcher
    ];

    home-manager.users.${username} = {lib, ...}: {
      home.activation.wineWayland = lib.hm.dag.entryAfter ["writeBoundary"] ''
        export WINEPREFIX="$HOME/.wine"
        export WINEDLLOVERRIDES="mscoree,mshtml="
        export DISPLAY=""
        if ! ${pkgs.gnugrep}/bin/grep -q '"Graphics"="wayland,x11"' "$WINEPREFIX/user.reg" 2>/dev/null; then
          if [ -d "$WINEPREFIX" ] && [ ! -s "$WINEPREFIX/system.reg" ]; then
            run rm -f "$WINEPREFIX"/*.reg "$WINEPREFIX/.update-timestamp"
          fi
          [ -s "$WINEPREFIX/system.reg" ] || run ${cfg.package}/bin/wineboot --init || true
          run ${cfg.package}/bin/wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d "wayland,x11" /f || true
          run ${cfg.package}/bin/wineserver -w || true
        fi
      '';
    };
  };
}
