{ config, pkgs, ... }:{
	hardware.enableRedistributableFirmware = true;
	hardware.graphics = {
		enable = true;
		extraPackages = with pkgs; [
			# amd核显, 缺了装
			
		];
	};
}