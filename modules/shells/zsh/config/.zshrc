setopt autocd interactivecomments nonomatch notify numericglobsort promptsubst
WORDCHARS=${WORDCHARS//\/}
PROMPT_EOL_MARK=""

HISTFILE=~/.cache/zsh_history
HISTSIZE=5000
SAVEHIST=5000
setopt hist_expire_dups_first hist_ignore_dups hist_ignore_space hist_verify share_history

bindkey -e
bindkey ' ' magic-space
bindkey '^U' backward-kill-line
bindkey '^[[3~' delete-char
bindkey '^[[3;5~' kill-word
bindkey '^[[1;5C' forward-word
bindkey '^[[1;5D' backward-word
bindkey '^[[H' beginning-of-line
bindkey '^[OH' beginning-of-line
bindkey '^[[F' end-of-line
bindkey '^[OF' end-of-line
bindkey '^[[Z' undo

zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' rehash true
zstyle ':completion:*' group-name ''

if command -v dircolors >/dev/null 2>&1; then
  eval "$(dircolors -b)"
  zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
fi

command -v fzf >/dev/null 2>&1 && source <(fzf --zsh)

ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6e738d'
VIRTUAL_ENV_DISABLE_PROMPT=1
PROMPT=$'%F{%(#.blue.green)}┌──${VIRTUAL_ENV:+($(basename $VIRTUAL_ENV))─}(%B%F{%(#.red.blue)}%n㉿%m%b%F{%(#.blue.green)})-[%B%F{reset}%(6~.%-1~/…/%4~.%5~)%b%F{%(#.blue.green)}]\n└─%B%(#.%F{red}#.%F{blue}$)%b%F{reset} '
precmd() {
  if [ -z "$_NEW_LINE_BEFORE_PROMPT" ]; then _NEW_LINE_BEFORE_PROMPT=1; else print ""; fi
}

alias ls='ls --color=auto' ll='ls -l' la='ls -A'
alias grep='grep --color=auto' diff='diff --color=auto' ip='ip --color=auto'
alias sd=sudo nv=nvim pd=podman db=distrobox
alias ns='sudo nixos-rebuild switch --flake' nb='sudo nixos-rebuild boot --flake'
