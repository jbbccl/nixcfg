{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.apps.toolkits.neovim;
in {
  options.apps.toolkits.neovim.enable = lib.mkEnableOption "Neovim CLI editor";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.wl-clipboard];

    programs.neovim = {
      enable = true;
      viAlias = true;
      vimAlias = true;
      defaultEditor = true;
      configure.customRC = ''
        lua << EOF
        vim.g.mapleader = " "
        local opt = vim.opt
        opt.number = true
        opt.relativenumber = true
        opt.cursorline = true
        opt.signcolumn = "yes"
        opt.scrolloff = 8
        opt.termguicolors = true
        opt.expandtab = true
        opt.shiftwidth = 2
        opt.tabstop = 2
        opt.smartindent = true
        opt.wrap = false
        opt.swapfile = false
        opt.backup = false
        opt.undofile = true
        opt.hlsearch = false
        opt.incsearch = true
        opt.ignorecase = true
        opt.smartcase = true
        opt.mouse = "a"
        opt.clipboard = "unnamedplus"
        EOF
      '';
    };
  };
}
