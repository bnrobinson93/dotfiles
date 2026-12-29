require("config.remote_clipboard").setup()

local opt = vim.opt
opt.clipboard = ""
opt.confirm = false
opt.spell = true
opt.spelloptions:append("camel")
-- Pin zg/zw additions (shared with harper-ls userDictPath) instead of letting nvim pick an rtp dir.
opt.spellfile = vim.fn.stdpath("config") .. "/spell/en.utf-8.add"
opt.guicursor = "n-v-c-sm:block-Cursor,i-ci-ve:ver35-Cursor,r-cr-o:hor30-Cursor"
opt.mouse = "nv"
opt.softtabstop = 2
opt.swapfile = false
opt.undodir = vim.env.HOME .. "/.vim/undodir"
opt.isfname:append("@-@")
opt.colorcolumn = "80,120"
opt.textwidth = 120

vim.g.netrw_banner = 0
vim.g.netrw_keepdir = 0
vim.g.lazyvim_lua_lsp = "emmylua_ls"
