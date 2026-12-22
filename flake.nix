{
  description = "Optimized NixOS Flake Configuration";

  # nixConfig = {
  #   extra-substituters = ["https://pwndbg.cachix.org" "https://deepseek-harness-nix.cachix.org"];
  #   extra-trusted-public-keys = [
  #     "pwndbg.cachix.org-1:HhtIpP7j73SnuzLgobqqa8LVTng5Qi36sQtNt79cD3k="
  #     "deepseek-harness-nix.cachix.org-1:5NrkwLN9veNMhiINtU5ZeV4isXFhFsOwn6Ms7J1M+TA="
  #   ];
  # };

  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";

    nixpkgs.follows = "nixpkgs-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # 固定 2026-12-08 rev
    sops-nix = {
      url = "github:Mic92/sops-nix/031cadb3ecf121a36c6808fd920bc7475e4215e7";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # 固定 2026-12-21 rev
    deepseek-harness = {
      url = "github:moraxyc/deepseek-harness.nix/886f582c68c2be99e85368817f63e17692894ef7";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    i915-sriov = {
      url = "https://github.com/strongtz/i915-sriov-dkms/archive/refs/tags/2026.11.26.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    ...
  }: let
    system = "x86_64-linux";

    sharedModules = [
      inputs.home-manager.nixosModules.home-manager
      inputs.sops-nix.nixosModules.sops
      ({username, ...}: {
        system.stateVersion = "25.11";
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          backupFileExtension = "backup";
          startAsUserService = nixpkgs.lib.mkDefault true;
          users.${username}.home.stateVersion = "26.05";
        };
      })
    ];

    mkSystem = hostName: modules:
      nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {inherit self inputs hostName;};
        modules = sharedModules ++ modules;
      };
  in {
    nixosConfigurations = {
      lap = mkSystem "lap" [
        inputs.i915-sriov.nixosModules.default
        ./host/lap/configuration.nix
      ];
      pc = mkSystem "pc" [./host/pc/configuration.nix];
      hjl = mkSystem "hjl" [./host/hjl/configuration.nix];
      install-iso = mkSystem "iso-installer" [./host/install-iso/configuration.nix];
    };
  };
}
