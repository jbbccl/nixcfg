{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.apps.services.ai.antigravity;

  agyFhs = pkgs.buildFHSEnv {
    name = "agy";
    inherit (pkgs.antigravity-cli) meta;
    targetPkgs = p:
      with p; [
        antigravity-cli
        bashInteractive
        coreutils
        findutils
        gnugrep
        gnused
        gawk
        diffutils
        which
        git
        ripgrep
        fd
        jq
        curl
        procps
        util-linux
        gnutar
        gzip
        xz
        python3
        config.nix.package
      ];
    # buildFHSEnv replaces /etc with tmpfs; expose /etc/nixos for editing NixOS configs
    extraBwrapArgs = ["--bind-try /etc/nixos /etc/nixos"];
    # sbox only mounts FHS dirs, breaking ld-linux and /nix/store symlinks unless /nix/store is added
    runScript = pkgs.writeShellScript "agy-fhs-run" ''
      exec ${pkgs.antigravity-cli}/bin/agy --add-dir /nix/store "$@"
    '';
  };
in {
  options.apps.services.ai.antigravity.enable = lib.mkEnableOption "Antigravity IDE and CLI";

  config = lib.mkIf cfg.enable {
    security.allowUserNamespaces = true;
    home-manager.users.${username}.home.packages = [
      # pkgs.antigravity-ide
      agyFhs
    ];
  };
}
