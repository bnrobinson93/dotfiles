local function syntax_hl(c, str_fg, italic)
  local fn = vim.tbl_extend("force", { fg = c.blue }, italic)
  return {
    ["@function"] = fn,
    ["@function.call"] = fn,
    ["@lsp.mod.declaration"] = fn,
    ["@variable.builtin"] = vim.tbl_extend("force", { fg = c.teal }, italic),
    ["@variable.member"] = vim.tbl_extend("force", { fg = c.yellow }, italic),
    String = { fg = str_fg },
  }
end

return {
  {
    "catppuccin/nvim",
    opts = {
      flavour = "mocha",
      transparent_background = true,
      custom_highlights = function(c)
        return syntax_hl(c, c.flamingo, { style = { "italic" } })
      end,
    },
  },
  {
    "tokyonight.nvim",
    opts = {
      style = "storm",
      transparent = true,
      on_highlights = function(hl, c)
        for k, v in pairs(syntax_hl(c, c.blue1, { italic = true })) do
          hl[k] = v
        end
      end,
    },
  },
  { "LazyVim/LazyVim", opts = { colorscheme = "catppuccin-nvim" } },
}
