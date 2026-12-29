{
  description = "Optimized NixOS Flake Configuration";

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

    deepseek-harness = {
      url = "github:moraxyc/deepseek-harness.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    ...
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};

    sharedModules = [
      inputs.home-manager.nixosModules.home-manager
      inputs.sops-nix.nixosModules.sops
      ({username, ...}: {
        # 优先级 1100 低于 mkDefault(1000)，避免与 installation-cd-base.nix 的 mkDefault 冲突且允许下游覆盖
        system.stateVersion = nixpkgs.lib.mkOverride 1100 "25.11";
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          backupFileExtension = "backup";
          startAsUserService = nixpkgs.lib.mkDefault true;
          users.${username}.home.stateVersion = nixpkgs.lib.mkDefault "26.05";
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
    lib.mkSystem = mkSystem;

    checks.${system}.features = import ./host/checks.nix self;

    apps.${system} = (import ./host/matrix.nix {
      inherit pkgs;
      hosts = self.nixosConfigurations;
      root = self.outPath;
    }) // {
      sync-id = {
        type = "app";
        program = nixpkgs.lib.getExe (pkgs.writeShellApplication {
          name = "sync-id";
          runtimeInputs = with pkgs; [syncthing openssl sops jq gnused coreutils diffutils gitMinimal];
          text = builtins.readFile ./features/network/sync/id.sh;
        });
      };
    };

    nixosModules = {
      common = ./host/common.nix;
      lite = ./profile/lite.nix;
      daily = ./profile/daily.nix;
      dev = ./profile/dev.nix;
      allin = ./profile/allin.nix;
    };

    nixosConfigurations = {
      lap = mkSystem "lap" [./host/lap/configuration.nix];
      pc = mkSystem "pc" [./host/pc/configuration.nix];
      hjl = mkSystem "hjl" [./host/hjl/configuration.nix];
      install-iso = mkSystem "iso-installer" [./host/install-iso/configuration.nix];
    };
  };
}
