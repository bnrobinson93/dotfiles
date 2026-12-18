return {
  { "nvim-mini/mini.surround", opts = { mappings = { add = "ys", delete = "ds", replace = "cs" } } },
  {
    "folke/which-key.nvim",
    opts = function(_, opts)
      opts.spec = vim.list_extend(opts.spec or {}, {
        { "ys", group = "surround > add" },
        { "ds", group = "surround > delete" },
        { "cs", group = "surround > change" },
      })
    end,
  },
}
