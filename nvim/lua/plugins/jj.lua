local has_jj = vim.fn.executable("jj") ~= 0

local function start_path()
  local arg = vim.fn.argv(0)
  return (type(arg) == "string" and arg ~= "") and vim.fn.fnamemodify(arg, ":p") or vim.fn.getcwd()
end

local function detect_vcs(path)
  return (has_jj and vim.fs.root(path, ".jj") and "jj") or (vim.fs.root(path, ".git") and "git") or nil
end

local function is_vcs(kind)
  return function()
    return detect_vcs(start_path()) == kind
  end
end
local jj_exists = is_vcs("jj")

local function jj_hunks_quickfix()
  local res = vim.system({ "jj", "diff", "--git", "--color=never" }):wait()
  if res.code ~= 0 then
    return vim.notify(res.stderr or "", vim.log.levels.ERROR)
  end
  local items, file = {}, nil
  for line in (res.stdout or ""):gmatch("[^\n]+") do
    file = line:match("^%-%-%- a/(.+)$") or line:match("^%+%+%+ b/(.+)$") or file
    if file and line:match("^@@") then
      local lnum = tonumber(line:match("^@@ %-%d+,?%d* %+(%d+)")) or 1
      items[#items + 1] = { filename = file, lnum = math.max(lnum, 1), text = line }
    end
  end
  vim.fn.setqflist({}, " ", { title = "JJ hunks", items = items })
  if #items == 0 then
    return vim.notify("No JJ hunks")
  end
  vim.cmd("copen")
end

local function jcall(mod, fn, ...)
  local args = { ... }
  return function()
    require(mod)[fn](unpack(args))
  end
end

local function jtug(sub)
  return function()
    require("jj.cmd").j(sub)
    require("jj.cmd").log({})
  end
end

local function jmap(k, fn, desc, ic, col)
  return { "<leader>j" .. k, fn, desc = "JJ " .. desc, icon = ic and { icon = ic, color = col } or nil }
end

return {
  { "bnrobinson93/jj-signs.nvim", event = "LazyFile", cond = jj_exists, opts = {} },
  {
    "lewis6991/gitsigns.nvim",
    cond = is_vcs("git"),
    opts = function(_, opts)
      local prev = opts.on_attach
      opts.on_attach = function(bufnr)
        local path = vim.api.nvim_buf_get_name(bufnr)
        if path ~= "" and detect_vcs(path) ~= "git" then
          return false
        end
        return prev and prev(bufnr)
      end
    end,
  },
  { "JulianNymark/neojjit", keys = { { "<leader>jj", jcall("neojjit", "open"), desc = "Neojjit" } } },
  {
    "folke/which-key.nvim",
    opts = function(_, opts)
      if vim.g.vscode or not jj_exists() then
        return
      end
      opts.spec = vim.list_extend(opts.spec or {}, {
        { "<leader>j", group = "JJ VCS", icon = "" },
        jmap("n", jcall("jj.cmd", "new"), "new"),
        jmap("c", jcall("jj.cmd", "commit"), "commit"),
        jmap("s", jcall("jj.picker", "status"), "status", "󱖫", "green"),
        jmap("f", jcall("jj.picker", "file_history"), "file history", "", "blue"),
        jmap("h", jj_hunks_quickfix, "hunks quickfix", "󰈙", "orange"),
        jmap("d", jcall("jj.cmd", "describe"), "describe", "", "orange"),
        jmap("l", jcall("jj.cmd", "log", { summary = false }), "log", "", "azure"),
        jmap("L", jcall("jj.cmd", "log", { revisions = "bases::@" }), "log entire branch", "", "blue"),
        jmap("t", jtug("tug"), "tug", "󰓂", "cyan"),
        jmap("T", jtug("tug-"), "tug-", "󰓂", "cyan"),
        jmap("D", jcall("jj.diff", "open_vdiff"), "diff current buffer", "", "red"),
        jmap("b", jcall("jj.annotate", "line"), "line blame"),
        jmap("a", jcall("jj.cmd", "j", "absorb"), "absorb"),
      })
    end,
  },
  {
    "NicolasGB/jj.nvim",
    branch = "main",
    cond = jj_exists,
    opts = { cmd = { describe = { editor = { keymaps = { close = { "<Esc>", "<C-c>", "q" } } } } } },
  },
  {
    "julienvincent/hunk.nvim",
    cmd = { "DiffEditor" },
    opts = {
      ui = { tree = { width = 40 } },
      icons = { selected = "●", deselected = "○", partially_selected = "" },
    },
  },
  { "rafikdraoui/jj-diffconflicts", cmd = { "JJDiffConflicts" } },
}
