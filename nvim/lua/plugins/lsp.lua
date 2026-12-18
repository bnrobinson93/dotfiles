local function harper_linters()
  local out, vault = {}, vim.env.ZETTELKASTEN
  if vault and vault ~= "" then
    local ok, lines = pcall(vim.fn.readfile, vault .. "/.obsidian/plugins/harper/data.json")
    if ok then
      -- luanil drops JSON nulls (harper defaults) so only explicit true/false toggles survive.
      local ok_j, data = pcall(vim.json.decode, table.concat(lines, "\n"), { luanil = { object = true } })
      if ok_j and type(data) == "table" and type(data.lintSettings) == "table" then
        out = vim.tbl_extend("force", out, data.lintSettings)
      end
    end
  end
  out.SpellCheck, out.ExpandMemoryShorthands = false, false
  return out
end

return {
  "neovim/nvim-lspconfig",
  opts = {
    inlay_hints = { enabled = false },
    servers = {
      -- obsidian.nvim ships its own in-process LSP for vault markdown
      marksman = {
        root_dir = function(bufnr, on_dir)
          local vault = vim.fs.normalize(vim.env.ZETTELKASTEN or (vim.env.HOME .. "/Documents/Vault"))
          local path = vim.fs.normalize(vim.api.nvim_buf_get_name(bufnr))
          if path ~= vault and not vim.startswith(path, vault .. "/") then
            on_dir(vim.fs.root(bufnr, { ".marksman.toml", ".git" }))
          end
        end,
      },
      bashls = {
        handlers = {
          ["textDocument/publishDiagnostics"] = function(err, res, ...)
            if not err and res and res.uri and vim.fs.basename(vim.uri_to_fname(res.uri)):match("^%.env") then
              return
            end
            return vim.lsp.diagnostic.on_publish_diagnostics(err, res, ...)
          end,
        },
      },
      harper_ls = {
        filetypes = { "markdown", "text" },
        on_init = function(client)
          local warn = { severity = { min = vim.diagnostic.severity.WARN } }
          vim.diagnostic.config({ virtual_text = warn, signs = warn }, vim.lsp.diagnostic.get_namespace(client.id))
        end,
        settings = {
          ["harper-ls"] = {
            userDictPath = vim.fn.stdpath("config") .. "/spell/en.utf-8.add",
            linters = harper_linters(),
          },
        },
      },
    },
  },
}
