local api = vim.api
local vault_path = vim.env.ZETTELKASTEN or (vim.env.HOME .. "/Documents/Vault")
local drop_marker = "__DROP_LINE__"

-- List-valued frontmatter keys; any other key turning into a list is Note:merge damage.
local list_keys =
  vim.split("aliases attendies author categories consulted deciders driver format informed location tags type", " ")

local function template_title(ctx)
  local title = ctx and ctx.partial_note and ctx.partial_note:display_name()
  return (title and title ~= "") and title or ""
end

local function normalize_metadata(out)
  for key, value in pairs(out) do
    local is_list = vim.list_contains(list_keys, key)
    if is_list and type(value) == "string" and value ~= "" then
      value = { value }
      out[key] = value
    end
    if type(value) == "table" and vim.islist(value) then
      local seen, deduped = {}, {}
      for _, item in ipairs(value) do
        if not seen[item] then
          seen[item], deduped[#deduped + 1] = true, item
        end
      end
      out[key] = is_list and deduped or deduped[1]
    end
  end
  return out
end

local function note_body_lines(bufnr)
  if not (bufnr and api.nvim_buf_is_valid(bufnr)) then
    return {}
  end
  local lines = api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local close = lines[1] == "---" and vim.fn.index(lines, "---", 1) or -1
  return close >= 0 and vim.list_slice(lines, close + 2) or lines
end

-- "## Links:" and "## Links" are the same section in legacy notes.
local function heading_key(text)
  return (vim.trim(text):gsub("[:%s]+$", ""):lower())
end

local function existing_headings(bufnr)
  local seen = {}
  for _, line in ipairs(note_body_lines(bufnr)) do
    local h = line:match("^#+%s+(.+)$")
    if h then
      seen[heading_key(h)] = true
    end
  end
  return seen
end

local function buffer_has(bufnr, pattern)
  for _, line in ipairs(note_body_lines(bufnr)) do
    if line:match(pattern) then
      return true
    end
  end
  return false
end

-- Skip H1/H2 sections the note already has (and any body H1 when one exists, for MD025).
local function drop_known_sections(body, seen, has_h1)
  local kept, skipping = {}, false
  for line in (body .. "\n"):gmatch("([^\n]*)\n") do
    local hashes, heading = line:match("^(#+)%s+(.+)$")
    if hashes and #hashes <= 2 then
      local key = heading_key(heading)
      skipping = seen[key] or (#hashes == 1 and has_h1) or false
      seen[key] = true
    end
    if not skipping then
      kept[#kept + 1] = line
    end
  end
  return table.concat(kept, "\n")
end

-- Substitutions cannot delete lines directly, so sweep drop_marker and its trailing blank line.
local function strip_dropped_lines(bufnr)
  if not (bufnr and api.nvim_buf_is_valid(bufnr)) then
    return
  end
  local lines, kept, i, dropped = api.nvim_buf_get_lines(bufnr, 0, -1, false), {}, 1, false
  while i <= #lines do
    if vim.trim(lines[i]) == drop_marker then
      dropped = true
      i = i + ((lines[i + 1] and lines[i + 1]:match("^%s*$")) and 2 or 1)
    else
      kept[#kept + 1] = lines[i]
      i = i + 1
    end
  end
  if dropped then
    api.nvim_buf_set_lines(bufnr, 0, -1, false, kept)
  end
end

local function alias_title(ctx)
  local title = template_title(ctx)
  local stripped = vim.trim((title:gsub("^%d%d%d%d%-%d%d%-%d%d%s+", ""):gsub("%s+%d%d%d%d%-%d%d%-%d%d$", "")))
  return stripped ~= "" and stripped or title
end

-- Keep bare first-name aliases unique across the vault so [[Name]] keeps pointing to the first person.
local function person_aliases(ctx)
  local title = template_title(ctx)
  local first, last = title:match("^(%S+)%s+(%S+)")
  first = first or title:match("^(%S+)")
  if not first then
    return "[]"
  end
  local w = vim.fn.escape(first, "\\.^$*+?()[]{}|") .. "('s)?"
  local rg = function(a)
    return vim.system(vim.list_extend({ "rg" }, a)):wait().stdout ~= ""
  end
  local claimed = rg({
    "-il",
    "--glob",
    "*.md",
    "-e",
    "^\\s*- [\"']?" .. w .. "[\"']?\\s*$",
    "-e",
    "^aliases:.*[\\[, \"']" .. w .. "[\"',\\]]",
    vault_path,
  }) or rg({ "--files", "--iglob", "**/" .. first .. ".md", "--iglob", "**/" .. first .. "'s.md", vault_path })
  local aliases = claimed and {} or { first, first .. "'s" }
  if last then
    aliases[#aliases + 1] = first .. " " .. last:sub(1, 1)
  end
  return vim.json.encode(aliases)
end

local function noon(year, month, day)
  return os.time({ year = year, month = month, day = day, hour = 12 })
end

local function month_ts(ctx, offset)
  local y, m = template_title(ctx):match("(%d%d%d%d)%-(%d%d)")
  return noon(tonumber(y) or tonumber(os.date("%Y")), (tonumber(m) or tonumber(os.date("%m"))) + offset, 1)
end

-- Sunday-Saturday weeks matching Obsidian periodic-notes (gggg-[W]ww): week 1 contains Jan 1.
local function week_name(ts)
  local t = os.date("*t", ts)
  local sat = os.date("*t", noon(t.year, t.month, t.day + 7 - t.wday))
  return string.format("%d-W%02d", sat.year, math.floor((sat.yday - 1) / 7) + 1)
end

local function week_ts(ctx, offset)
  local y, w = template_title(ctx):match("(%d%d%d%d)%-W(%d%d)")
  local t = os.date("*t", y and noon(tonumber(y), 1, 1 + (tonumber(w) - 1) * 7) or nil)
  return noon(t.year, t.month, t.day - t.wday + 4 + offset * 7)
end

local function weekly_significant(ctx)
  local first, blocks = os.date("*t", month_ts(ctx, 0)), {}
  for day = 1 + (4 - first.wday) % 7, 31, 7 do
    local wed = noon(first.year, first.month, day)
    if os.date("*t", wed).month ~= first.month then
      break
    end
    local w = week_name(wed)
    blocks[#blocks + 1] = ("> **[[%s]]**\n> ![[%s#^significant]]"):format(w, w)
  end
  return ">[!summary]- Weekly significant events\n" .. table.concat(blocks, "\n>\n")
end

local function year_ts(ctx, offset)
  local title = template_title(ctx)
  local y = title:match("%d%d%d%d%-W%d%d") and os.date("%Y", week_ts(ctx, 0)) or title:match("(%d%d%d%d)")
  return noon((tonumber(y) or tonumber(os.date("%Y"))) + offset, 1, 1)
end

local function day_ts(ctx, offset)
  local y, m, d = template_title(ctx):match("(%d%d%d%d)%-(%d%d)%-(%d%d)")
  return y and noon(tonumber(y), tonumber(m), tonumber(d) + offset) or (os.time() + offset * 86400)
end

local function jump_to_template_cursor(bufnr)
  bufnr = bufnr or 0
  if not api.nvim_buf_is_valid(bufnr) then
    return
  end
  for row, line in ipairs(api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    local col = line:find("__CURSOR__", 1, true)
    if col then
      api.nvim_buf_set_lines(bufnr, row - 1, row, false, { (line:gsub("__CURSOR__", "", 1)) })
      return vim.defer_fn(function()
        local win = api.nvim_buf_is_valid(bufnr) and vim.fn.bufwinid(bufnr) or -1
        if win ~= -1 then
          pcall(api.nvim_set_current_win, win)
          pcall(api.nvim_win_set_cursor, win, { row, col - 1 })
          vim.cmd("startinsert")
        end
      end, 20)
    end
  end
end

local function schedule_cleanup(ctx)
  local bufnr = ctx and ctx.location and ctx.location[1]
  if bufnr then
    vim.schedule(function()
      strip_dropped_lines(bufnr)
      jump_to_template_cursor(bufnr)
    end)
  end
end

local function wrap_key(before, after)
  return function()
    local mode = api.nvim_get_mode().mode
    if mode == "v" or mode == "V" then
      local sr, sc, er, ec = vim.fn.line("v") - 1, vim.fn.col("v") - 1, vim.fn.line(".") - 1, vim.fn.col(".")
      if sr > er or (sr == er and sc > ec) then
        sr, er, sc, ec = er, sr, ec, sc
      end
      local ls = api.nvim_buf_get_lines(0, sr, sr + 1, false)[1] or ""
      local le = sr == er and ls or (api.nvim_buf_get_lines(0, er, er + 1, false)[1] or "")
      local has = sc >= #before and ls:sub(sc - #before + 1, sc) == before and le:sub(ec + 1, ec + #after) == after
      vim.cmd("normal! \27")
      api.nvim_buf_set_text(0, er, ec, er, ec + (has and #after or 0), has and {} or { after })
      api.nvim_buf_set_text(0, sr, sc - (has and #before or 0), sr, sc, has and {} or { before })
    else
      local row, col = unpack(api.nvim_win_get_cursor(0))
      local line = api.nvim_buf_get_lines(0, row - 1, row, false)[1] or ""
      local pos = #line > 0 and (math.min(col, #line - 1) + 1) or nil
      if pos and line:sub(pos, pos):match("%s") then
        pos = line:find("%S", pos)
      end
      if not pos then
        return
      end
      local s = line:sub(1, pos):match("()%S+$")
      local _, e = line:find("%S+", s)
      local word = line:sub(s, e)
      local wrapped = #word >= #before + #after and word:sub(1, #before) == before and word:sub(-#after) == after
      local out = wrapped and word:sub(#before + 1, -#after - 1) or (before .. word .. after)
      api.nvim_buf_set_text(0, row - 1, s - 1, row - 1, e, { out })
    end
  end
end

local function insert_footnote()
  local lines, max_n = api.nvim_buf_get_lines(0, 0, -1, false), 0
  for n in table.concat(lines, "\n"):gmatch("%[%^(%d+)%]") do
    max_n = math.max(max_n, tonumber(n))
  end
  local next_n = max_n + 1
  api.nvim_put({ "[^" .. next_n .. "]" }, "c", false, true)
  vim.cmd("normal! m'")
  local fin = api.nvim_win_get_cursor(0)[1]
  while fin < #lines and lines[fin + 1] ~= "" do
    fin = fin + 1
  end
  while fin + 2 <= #lines and lines[fin + 1] == "" and lines[fin + 2]:match("^%[%^%d+%]:") do
    fin = fin + 2
  end
  local ref = "[^" .. next_n .. "]: "
  api.nvim_buf_set_lines(0, fin, fin, false, { "", ref })
  api.nvim_win_set_cursor(0, { fin + 2, #ref })
  vim.cmd("startinsert")
end

local function find_note_path(target)
  if target == "" then
    return api.nvim_buf_get_name(0)
  end
  if target:find("/", 1, true) then
    local p = vault_path .. "/" .. target .. ".md"
    return vim.uv.fs_stat(p) and p or nil
  end
  local want = (target .. ".md"):lower()
  return vim.fs.find(function(n)
    return n:lower() == want
  end, { path = vault_path, type = "file", limit = 1 })[1]
end

-- Plain [[target]] preview; ![[embeds]] stay with obsidian.nvim.
local function resolve_link()
  local _, _, _, ref = require("obsidian.api").cursor_link()
  if not ref or ref.embed or ref.kind ~= "wiki" then
    return nil
  end
  local path = find_note_path(ref.target)
  local note = path
    and require("obsidian.note").from_file(
      path,
      { collect_anchor_links = true, collect_blocks = true, load_contents = true }
    )
  local lines = note and note.contents
  if not lines then
    return nil
  end

  local section = {}
  if ref.block then
    local block = note:resolve_block(ref.block)
    if not block then
      return nil
    end
    local r = block.section and block.section.content_range
    for i = r and (r.start_row + 1) or block.line, r and r.end_row or block.line do
      section[#section + 1] = (lines[i]:gsub("%s*%^[%w%d][%w%d-]*%s*$", ""))
    end
  elseif ref.anchor then
    local a = note:resolve_anchor_link(ref.anchor)
    if not a then
      return nil
    end
    for i = a.line + 1, #lines do
      local hashes = lines[i]:match("^(#+)%s")
      if hashes and #hashes <= a.level then
        break
      end
      section[#section + 1] = lines[i]
    end
  else
    section = note:body_lines()
  end

  -- Peel outer blockquotes only while every non-blank line is quoted so nested quotes stay intact.
  local text = table.concat(section, "\n")
  while text:match("%S") and not ("\n" .. text):match("\n[ \t]*[^ \t\n>]") do
    text = ("\n" .. text):gsub("\n[ \t]*>[ \t]?", "\n"):sub(2)
  end
  section = vim.split(text:gsub("%s+$", ""), "\n", { plain = true })
  local label = require("obsidian.link.parser").format(ref.target, ref.anchor, ref.block)
  return (text:match("%S") and section or nil), " " .. label .. " "
end

-- First K previews the link read-only; second K focuses it (matching LSP hover).
local link_preview_win = nil
local function link_hover()
  if link_preview_win and api.nvim_win_is_valid(link_preview_win) then
    return api.nvim_set_current_win(link_preview_win)
  end
  local name = api.nvim_buf_get_name(0)
  local section, title
  if vim.startswith(name, vault_path) and name:match("%.md$") then
    section, title = resolve_link()
  end
  if not section then
    return vim.lsp.buf.hover()
  end
  local buf, win = vim.lsp.util.open_floating_preview(section, "markdown", {
    focus_id = "obsidian_link",
    border = "rounded",
    title = title,
    max_width = 80,
    max_height = 20,
  })
  link_preview_win = win
  vim.keymap.set("n", "<Esc>", "<cmd>bdelete<cr>", { buffer = buf, nowait = true, silent = true })
end

local customizations = {}
for dir, names in pairs({
  ["0-Inbox"] = { "just processing", "meeting" },
  ["2-Areas/Bible/Learning"] = { "highlands", "sermon" },
  ["2-Areas/Bible/Teaching"] = { "bible brad" },
  ["2-Areas/Bible/Topics"] = { "bible insight", "bible study note" },
  ["2-Areas/Virtru"] = { "adr", "spike", "sprint review" },
  ["3-Resources"] = { "book" },
  ["3-Resources/People"] = { "person" },
  ["3-Resources/Places"] = { "place" },
  ["3-Resources/Recipes"] = { "recipe" },
  ["Periodic"] = { "yearly" },
  ["Periodic/Monthly"] = { "monthly" },
  ["Periodic/Weekly"] = { "weekly" },
}) do
  for _, n in ipairs(names) do
    customizations[n] = { notes_subdir = dir }
  end
end

local function fmt(fn, pattern, offset)
  return function(ctx)
    return os.date(pattern, fn and fn(ctx, offset) or nil)
  end
end
local function wk(fn, offset)
  return function(ctx)
    return week_name(fn(ctx, offset))
  end
end
local function once(pat, val, prefix)
  return function(ctx)
    local b = ctx and ctx.location and ctx.location[1]
    schedule_cleanup(ctx)
    local hit = pat == "links" and existing_headings(b).links or (pat and pat ~= "links" and buffer_has(b, pat))
    return hit and drop_marker or ((prefix or "") .. (type(val) == "function" and val(ctx) or val))
  end
end

local subs
subs = {
  alias_title = alias_title,
  person_aliases = person_aliases,
  h1 = once("^#%s+", alias_title, "# "),
  links = once("links", "## Links"),
  date_footer = once("%[%[%d%d%d%d%-%d%d%-%d%d%]%]", fmt(nil, "[[%Y-%m-%d]]")),
  cursor = once(nil, "__CURSOR__"),
  content = "",
  datetime = fmt(nil, "%Y%m%d%H%M%S"),
  sprint = function()
    return tostring(4 + math.floor((os.time() - os.time({ year = 2026, month = 4, day = 2 })) / (86400 * 28)))
  end,
  current_month = fmt(day_ts, "%Y-%m", 0),
  last_week = wk(week_ts, -1),
  month = fmt(week_ts, "%Y-%m", 0),
  next_month = fmt(month_ts, "%Y-%m", 1),
  next_week = wk(week_ts, 1),
  next_year = fmt(year_ts, "%Y", 1),
  prev_month = fmt(month_ts, "%Y-%m", -1),
  prev_week = wk(week_ts, -1),
  prev_year = fmt(year_ts, "%Y", -1),
  tomorrow = fmt(day_ts, "%Y-%m-%d", 1),
  week = wk(day_ts, 0),
  year = fmt(year_ts, "%Y", 0),
  yesterday = fmt(day_ts, "%Y-%m-%d", -1),
  body = function(ctx, name)
    local ok, lines = pcall(vim.fn.readfile, vault_path .. "/99-System/templates/bodies/" .. name .. " Body.md")
    if not ok then
      return ""
    end
    local extra = {
      cursor = "__CURSOR__",
      quarter = function(c)
        return tostring(math.ceil(tonumber(os.date("%m", month_ts(c, 0))) / 3))
      end,
      weekly_significant = weekly_significant,
    }
    local body = table.concat(lines, "\n"):gsub("{{(%w+)}}", function(k)
      local v = extra[k] or (k == "month" or k == "week" or k == "year") and subs[k]
      return type(v) == "function" and v(ctx) or v or nil
    end)
    local bufnr = ctx and ctx.location and ctx.location[1]
    schedule_cleanup(ctx)
    return drop_known_sections(body, existing_headings(bufnr), buffer_has(bufnr, "^#%s+"))
  end,
}

return {
  -- Take over LazyVim's LSP-attach K keymap rather than racing it with an autocmd.
  { "neovim/nvim-lspconfig", opts = { servers = { ["*"] = { keys = { { "K", link_hover, desc = "Hover" } } } } } },
  {
    "obsidian-nvim/obsidian.nvim",
    version = "*",
    priority = 100,
    ft = "markdown",
    init = function()
      api.nvim_create_autocmd("BufReadPost", {
        pattern = vault_path .. "/**/*.md",
        callback = function(ev)
          jump_to_template_cursor(ev.buf)
        end,
      })
    end,
    opts = {
      attachments = { folder = "99-System/attachments" },
      legacy_commands = false,
      workspaces = { { name = "primary", path = vault_path, overrides = { notes_subdir = "0-Inbox" } } },
      completion = { create_new = false },
      checkbox = { order = { " ", "x", "-", "/", "!", "*", ">", "<", "+" }, create_new = false },
      daily_notes = { folder = "Periodic/Daily", template = "Daily.md", default_tags = {} },
      footer = { enabled = false },
      note = { template = "Zettel.md" },
      new_notes_location = "notes_subdir",
      ui = { enable = false },
      frontmatter = {
        enabled = function(path)
          return not vim.startswith(tostring(path), "99-System/templates/")
        end,
        func = function(note)
          local out = vim.tbl_deep_extend("force", {}, note.metadata or {})
          out.id, out.updated, out.url = nil, os.date("%Y-%m-%dT%H:%M"), note.url or out.url
          out.aliases = (out.aliases and #out.aliases > 0) and out.aliases or nil
          out.tags = (out.tags and #out.tags > 0) and out.tags or nil
          return normalize_metadata(out)
        end,
      },
      note_id_func = function(title)
        return title and vim.trim((title:gsub("^['\"]", ""):gsub("['\"]$", ""):gsub('[<>:"/\\|?*]', "")))
          or tostring(os.time())
      end,
      templates = { folder = "99-System/templates/nvim", customizations = customizations, substitutions = subs },
    },
    keys = {
      { "<M-S-e>", "<cmd>Obsidian template Evergreen<cr>", desc = "Open Daily Note", mode = "n", buffer = true },
      { "<M-S-d>", "<cmd>Obsidian today<cr>", desc = "Open Daily Note", mode = "n", buffer = true },
      { "<M-S-t>", "<cmd>Obsidian template<cr>", desc = "Insert template", mode = { "n", "i" }, buffer = true },
      { "<M-n>", "<cmd>Obsidian new_from_template<cr>", desc = "New from template", mode = "n", buffer = true },
      { "<M-S-l>", wrap_key("[[", "]]"), desc = "Create Internal Link", mode = { "n", "v" }, buffer = true },
      { "<leader>cb", wrap_key("**", "**"), desc = "Bold", mode = { "n", "v" }, buffer = true },
      { "<leader>ci", wrap_key("_", "_"), desc = "Italics", mode = { "n", "v" }, buffer = true },
      {
        "<C-l>",
        function()
          -- The public toggle always walks `checkbox.order`, which <CR> already does.
          require("obsidian.actions")._toggle_checkbox({ " ", "x" })
        end,
        desc = "Check/uncheck todo",
        mode = { "n", "i" },
        ft = "markdown",
      },
      { "<F1>", insert_footnote, desc = "Insert footnote", mode = "i", buffer = true },
      { "<leader>xt", "<cmd>Obsidian tags todo<cr>", desc = "Obsidian #todo tags", mode = "n", buffer = true },
    },
  },
}
