local last_cwd, last_is_jj, last_jj_label = nil, false, ""

local function is_jj()
  local cwd = vim.fn.getcwd()
  if cwd ~= last_cwd then
    last_cwd, last_is_jj = cwd, vim.fs.root(cwd, ".jj") ~= nil
  end
  return last_is_jj
end

local function not_jj()
  return not is_jj()
end

-- Cache last label so unattached buffers (explorer, dashboard) keep showing it.
local function jj_label()
  local d = vim.b.jjsigns_status_dict or {}
  local label = d.bookmark ~= "" and d.bookmark or d.description ~= "" and d.description or d.head ~= "" and d.head
  if not label then
    return last_jj_label
  end
  last_jj_label = #label > 20 and (label:sub(1, 17) .. "...") or label
  return last_jj_label
end

local function non_text_fg()
  return { fg = Snacks.util.color("NonText") }
end

return {
  "nvim-lualine/lualine.nvim",
  opts = {
    options = {
      component_separators = "|",
      refresh = { statusline = 1000, tabline = 1000, winbar = 1000 },
      section_separators = { left = "", right = "" },
    },
    extensions = { "nvim-dap-ui", "quickfix", "trouble" },
    sections = {
      lualine_b = {
        { jj_label, icon = "", cond = is_jj },
        { "branch", cond = not_jj },
        LazyVim.lualine.root_dir(),
        "filename",
        { "diagnostics", sources = { "nvim_diagnostic", "nvim_workspace_diagnostic" } },
      },
      lualine_c = {
        {
          "filetype",
          separator = "",
          color = { fg = "#585b70" },
          padding = { left = 2, right = 0 },
          colored = false,
          icon_only = true,
        },
        {
          "lsp_status",
          separator = "",
          color = non_text_fg,
          padding = { left = 0, right = 1 },
          icon = "",
          symbols = { done = "", separator = ", " },
          ignore_lsp = { "GitHub Copilot", "copilot" },
        },
      },
      lualine_z = {},
    },
  },
}
