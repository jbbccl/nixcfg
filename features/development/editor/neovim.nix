{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.features.neovim;
in {
  options.features.neovim.enable = lib.mkEnableOption "Neovim CLI editor";

  config = lib.mkIf cfg.enable {
    environment.sessionVariables.SOPS_EDITOR = lib.mkDefault "vim --clean";

    programs.neovim = {
      enable = true;
      viAlias = true;
      vimAlias = true;
      defaultEditor = true;
      configure = {
        packages.myVimPackage.start = [pkgs.vimPlugins.catppuccin-nvim];
        customRC = ''
          lua << EOF
          vim.g.mapleader = " "
          vim.g.maplocalleader = " "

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
          opt.hlsearch = true
          opt.incsearch = true
          opt.ignorecase = true
          opt.smartcase = true
          opt.splitright = true
          opt.splitbelow = true
          opt.confirm = true
          opt.updatetime = 250
          opt.timeoutlen = 400
          opt.mouse = "a"
          opt.clipboard = "unnamedplus"
          opt.list = true
          opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
          opt.path:append("**")

          require("catppuccin").setup({ flavour = "macchiato" })
          vim.cmd.colorscheme("catppuccin")

          local map = vim.keymap.set
          -- 保存 / 退出 / 取消高亮
          map({ "n", "i", "v" }, "<C-s>", "<Cmd>w<CR><Esc>", { desc = "Save file" })
          map("n", "<leader>w", "<Cmd>w<CR>", { desc = "Save file" })
          map("n", "<leader>q", "<Cmd>q<CR>", { desc = "Quit" })
          map("n", "<leader>Q", "<Cmd>qa<CR>", { desc = "Quit all" })
          map("n", "<Esc>", "<Cmd>nohlsearch<CR>")

          -- 窗口与 Buffer 快速切换
          map("n", "<C-h>", "<C-w>h", { desc = "Left window" })
          map("n", "<C-j>", "<C-w>j", { desc = "Lower window" })
          map("n", "<C-k>", "<C-w>k", { desc = "Upper window" })
          map("n", "<C-l>", "<C-w>l", { desc = "Right window" })
          map("n", "<S-h>", "<Cmd>bprevious<CR>", { desc = "Prev buffer" })
          map("n", "<S-l>", "<Cmd>bnext<CR>", { desc = "Next buffer" })
          map("n", "<leader>bd", "<Cmd>bdelete<CR>", { desc = "Delete buffer" })
          map("n", "<leader>e", "<Cmd>Ex<CR>", { desc = "File explorer" })

          -- 编辑手感增强
          map({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true })
          map({ "n", "x" }, "k", "v:count == 0 ? 'gk' : 'k'", { expr = true, silent = true })
          map("v", "<", "<gv")
          map("v", ">", ">gv")
          map("v", "J", ":m '>+1<CR>gv=gv", { silent = true })
          map("v", "K", ":m '<-2<CR>gv=gv", { silent = true })
          map("x", "p", '"_dP', { desc = "Paste without overwriting clipboard" })

          -- 复制闪烁提示 + 重新打开恢复上次光标位置
          vim.api.nvim_create_autocmd("TextYankPost", {
            callback = function() vim.highlight.on_yank({ timeout = 150 }) end,
          })
          vim.api.nvim_create_autocmd("BufReadPost", {
            callback = function(args)
              local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
              if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(args.buf) then
                pcall(vim.api.nvim_win_set_cursor, 0, mark)
              end
            end,
          })
          EOF
        '';
      };
    };
  };
}
