return {
  "L3MON4D3/LuaSnip",
  dependencies = { "rafamadriz/friendly-snippets" },
  opts = function(_, opts)
    local ls = require("luasnip")
    for ft, exts in pairs({
      lua = { "lua", "luadoc" },
      javascript = { "javascript" },
      typescript = { "typescript" },
      javascriptreact = { "react", "jsdoc", "react-es7", "next" },
      typescriptreact = { "react-ts", "tsdoc", "next-ts" },
    }) do
      ls.filetype_extend(ft, exts)
    end
    local root = vim.fn.stdpath("config") .. "/snippets"
    local paths =
      vim.tbl_map(vim.fs.dirname, vim.fs.find("package.json", { path = root, type = "file", limit = math.huge }))
    require("luasnip.loaders.from_vscode").lazy_load({ paths = paths })
    return opts
  end,
}
