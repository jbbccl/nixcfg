# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).
{ lib, self, ... }:
{
	imports = [
		./hardware-configuration.nix
		./driver.nix
		./boot.nix
		../common.nix
	];

	services.logind.settings.Login = {
		HandleLidSwitch = "suspend";
		HandleLidSwitchExternalPower = "lock";
	};

    # Esc  cap
    services.xserver.xkb.options = lib.mkForce "";
    
    secrets.path = "${self}/secrets/hjl";
    core.user.username = "hjl";
    desktop.winMgr.niri.mouseAccelSpeed = -0.2;

    apps = {
        toolkits = {
            misc.enable = true;
            typst.enable = true;
            vm-managers.enable = true;
            git.enable = true;
            neovim.enable = true;
            yazi.enable = true;
        };

        services = {
            ai.enable = true;
            ai.opencode.enable = true;
            ai.pi.enable = true;
            proxy.enable = true;
            proxy.mihomo.enable = true;
            remote.private = {
                vnc.enable = true;
                vnc.auto = true;
                streaming.enable = true;
                streaming.moonlight = true;
                easytier = {
                    enable = true;
                    ipv4 = "10.144.144.3/24";
                    peers = ["wss://app.bigdogbarks.top"];
                };
            };
            k8s = {
                k3s.enable = false;
                kind.enable = false;
            };
        };
        game = {
            wine.enable = false;
            misc.enable = true;
            steam.enable = true;
        };
        pentest = {
            misc.enable = false;
            wireshark.enable = false;
            yakit.enable = false;
        };
    };
}