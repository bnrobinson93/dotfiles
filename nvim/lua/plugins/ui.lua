return {
  { "nvim-treesitter/nvim-treesitter-context", opts = { multiline_threshold = 3 } },
  {
    "folke/noice.nvim",
    opts = {
      messages = { enabled = false },
      presets = { lsp_doc_border = true, command_palette = false, bottom_search = false },
    },
  },
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      opts.image = {
        enabled = true,
        resolve = function(path, src)
          local api = require("obsidian.api")
          return api.path_is_note(path) and api.resolve_image_path(src) or nil
        end,
      }
      opts.picker.win.input.delay = 100
      opts.picker.matcher = { frecency = true, cwd_bonus = true }
      opts.scroll = { enabled = false }
      -- Render JJSigns* in the right-side git statuscolumn slot alongside GitSigns*.
      opts.statuscolumn = vim.tbl_deep_extend("force", opts.statuscolumn or {}, {
        git = { patterns = { "GitSign", "MiniDiffSign", "JJSign" } },
      })
      table.insert(opts.dashboard.preset.keys, 3, {
        icon = "󰃭 ",
        key = "o",
        desc = "Today's Note",
        action = function()
          require("lazy").load({ plugins = { "obsidian.nvim" } })
          vim.cmd("Obsidian today")
        end,
      })
      return opts
    end,
  },
}
