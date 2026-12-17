-- Temporary workaround for https://github.com/obsidian-nvim/obsidian.nvim/issues/1069
-- Delete this file once obsidian.nvim stops calling search.resolve_note synchronously in BufWritePost.
local path_cache = {}

local function resolve_fast(vault, target)
  local hit = path_cache[target]
  if hit and vim.uv.fs_stat(hit) then
    return hit
  end
  if target:find("/", 1, true) then
    local p = vault .. "/" .. target .. ".md"
    hit = vim.uv.fs_stat(p) and p or nil
  else
    local want = (target .. ".md"):lower()
    hit = vim.fs.find(function(n)
      return n:lower() == want
    end, { path = vault, type = "file", limit = 1 })[1]
  end
  path_cache[target] = hit
  return hit
end

return {
  "obsidian-nvim/obsidian.nvim",
  opts = function(_, opts)
    local embed = require("obsidian.embed")
    if embed._fast_refresh_wrapped then
      return opts
    end
    embed._fast_refresh_wrapped = true
    local search, Note = require("obsidian.search"), require("obsidian.note")
    local orig_refresh, orig_resolve = embed.refresh, search.resolve_note
    local vault = vim.env.ZETTELKASTEN or (vim.env.HOME .. "/Documents/Vault")

    embed.refresh = function(buf)
      search.resolve_note = function(query, resolve_opts)
        local p = resolve_fast(vault, query)
        if p then
          local ok, note = pcall(Note.from_file, p, resolve_opts and resolve_opts.notes)
          if ok and note then
            return { note }
          end
        end
        return orig_resolve(query, resolve_opts)
      end
      local ok, err = pcall(orig_refresh, buf)
      search.resolve_note = orig_resolve
      if not ok then
        error(err)
      end
    end
    return opts
  end,
}
