local project = require("utils.project")

local biome_fts = vim.split(
  "angular css flow graphql html javascript javascriptreact json jsx less scss typescript typescriptreact vue yaml",
  " "
)

return {
  "stevearc/conform.nvim",
  opts = function(_, opts)
    local has_prettier = function(dir)
      return project.has_tool_config(dir, "prettier", "prettier")
    end
    opts.formatters = vim.tbl_deep_extend("force", opts.formatters or {}, {
      biome = {
        condition = function(_, ctx)
          return project.find_biome_config(ctx.dirname) ~= nil or not has_prettier(ctx.dirname)
        end,
      },
      prettier = {
        condition = function(_, ctx)
          return has_prettier(ctx.dirname)
        end,
      },
      ["markdownlint-cli2"] = {
        args = function(_, ctx)
          return { "$FILENAME", "--config", project.find_markdownlint_config(ctx.dirname), "--fix" }
        end,
        condition = function()
          return true
        end,
      },
    })
    opts.formatters_by_ft = opts.formatters_by_ft or {}
    for _, ft in ipairs(biome_fts) do
      opts.formatters_by_ft[ft] = { "biome", "prettier", stop_after_first = true }
    end
    opts.formatters_by_ft.markdown = { "prettier", stop_after_first = true }
  end,
}
