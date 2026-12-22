{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.modules.shells;
  anyEnabled = cfg.fish.enable || cfg.zsh.enable || cfg.git.enable;
in {
  imports = [
    ./fish/fish.nix
    ./zsh/zsh.nix
    ./git.nix
  ];

  config = lib.mkIf anyEnabled {
    home-manager.users.${username}.home.sessionPath = ["/home/${username}/.local/bin"];

    # ───── shell toolkits ─────────────────────────
    environment.systemPackages = with pkgs; [
      ripgrep
      fd
      fzf
      bat
      tree
      wget
      curl
      pciutils
      file
      btop
      jq
      openssl
    ];
  };
}
