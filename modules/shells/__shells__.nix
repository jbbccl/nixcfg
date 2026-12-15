{
  config,
  lib,
  pkgs,
  username,
  ...
}: {
  options.modules.shells.enable = lib.mkEnableOption "shells";

  imports = [
    ./fish/fish.nix
    ./zsh/zsh.nix
    ./git.nix
  ];

  config = lib.mkIf config.modules.shells.enable {
    modules.shells.git.enable = lib.mkDefault true;
    users.defaultUserShell = pkgs.fish;
    # users.users.${username}.shell = pkgs.fish;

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
