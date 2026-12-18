local api = vim.api
local autocmd = api.nvim_create_autocmd

if not vim.g.vscode then
  autocmd("FileType", {
    group = api.nvim_create_augroup("ProseWrap", { clear = true }),
    pattern = { "markdown", "text" },
    callback = function()
      vim.opt_local.textwidth = 0
      vim.opt_local.colorcolumn = ""
      vim.opt_local.breakindent = true
      vim.opt_local.conceallevel = 1
      vim.opt_local.spelllang = "en_us"
      vim.opt_local.foldlevel = 4
    end,
  })

  local yaml_ns, yaml_timer = api.nvim_create_namespace("YAML"), nil
  local function check_yaml_ws(buf)
    if not api.nvim_buf_is_valid(buf) then
      return
    end
    local diags = {}
    for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
      local trail = line:match("%s+$")
      if trail then
        diags[#diags + 1] = {
          lnum = i - 1,
          col = #line - #trail,
          end_col = #line,
          severity = vim.diagnostic.severity.HINT,
          message = "Trailing whitespace detected",
          source = "YAML",
        }
      end
    end
    vim.diagnostic.set(yaml_ns, buf, diags)
  end

  autocmd({ "BufRead", "BufNewFile", "TextChanged" }, {
    group = api.nvim_create_augroup("YAMLTrailingWhitespace", { clear = true }),
    pattern = { "*.yaml", "*.yml" },
    callback = function(ev)
      if ev.event ~= "TextChanged" then
        vim.opt_local.listchars:append("trail:·")
        vim.cmd("hi def link ExtraWhitespace RedrawDebugRecompose")
        vim.fn.matchadd("ExtraWhitespace", "\\s\\+$")
        return check_yaml_ws(ev.buf)
      end
      if yaml_timer then
        vim.fn.timer_stop(yaml_timer)
      end
      yaml_timer = vim.fn.timer_start(
        500,
        vim.schedule_wrap(function()
          check_yaml_ws(ev.buf)
        end)
      )
    end,
  })
end

api.nvim_create_user_command("W", "write", {})

autocmd({ "BufRead", "BufNewFile" }, {
  pattern = { "*.ts", "*.js", "*.tsx", "*.jsx" },
  callback = function()
    vim.opt_local.includeexpr = "tr(v:fname,'@','.')"
  end,
})
