{
  config,
  lib,
  pkgs,
  username,
  ...
}: let
  cfg = config.features;
in {
  imports = [
    ./kitty/kitty.nix
    ./fish/fish.nix
    ./zsh/zsh.nix
    ./git.nix
  ];

  config = lib.mkIf (cfg.fish.enable || cfg.zsh.enable) {
    environment.sessionVariables.FZF_DEFAULT_OPTS = "--height 60% --border --info=inline --prompt='➜ '";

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
      lsof
      file
      btop
      jq
      openssl
      netcat-gnu
    ];

    programs.bash = {
      promptInit = ''
        if [ "''${TERM-}" != "dumb" ]; then
          if ((EUID == 0)); then
            PS1='\n\[\e[34m\]┌──(\[\e[1;31m\]\u㉿\h\[\e[0;34m\])-[\[\e[1m\]\w\[\e[0;34m\]]\n└─\[\e[1;31m\]#\[\e[0m\] '
          else
            PS1='\n\[\e[32m\]┌──(\[\e[1;34m\]\u㉿\h\[\e[0;32m\])-[\[\e[1m\]\w\[\e[0;32m\]]\n└─\[\e[1;34m\]$\[\e[0m\] '
          fi
        fi
      '';

      shellAliases = {
        ls = "ls --color=auto";
        ll = "ls -l";
        la = "ls -A";
        grep = "grep --color=auto";
        diff = "diff --color=auto";
        ip = "ip --color=auto";
        sd = "sudo";
        nv = "nvim";
        pd = "podman";
        db = "distrobox";
        ns = "sudo nixos-rebuild switch --flake";
        nb = "sudo nixos-rebuild boot --flake";
      };

      interactiveShellInit = ''
        [[ -d "$HOME/.cache" ]] && HISTFILE="$HOME/.cache/bash_history"
        HISTSIZE=5000
        HISTFILESIZE=5000
        HISTCONTROL=ignoreboth:erasedups
        shopt -s autocd histappend checkwinsize globstar

        if [[ -t 0 ]]; then
          bind 'set completion-ignore-case on'
          bind 'set show-all-if-ambiguous on'
          bind 'set colored-stats on'
          bind 'set colored-completion-prefix on'
          bind '"\e[A": history-search-backward'
          bind '"\e[B": history-search-forward'
          bind '"\e[1;5C": forward-word'
          bind '"\e[1;5D": backward-word'
        fi

        command -v fzf >/dev/null 2>&1 && eval "$(fzf --bash)"
      '';
    };
  };
}
