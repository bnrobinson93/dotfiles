local project = require("utils.project")
local js_fts = { "javascript", "javascriptreact", "typescript", "typescriptreact" }
local ok_msg = "✓ ESLint --fix completed successfully!"

local function use_biome(dir)
  return project.find_biome_config(dir) ~= nil or not project.has_tool_config(dir, "eslint", "eslintConfig")
end

local function run_eslint(extra_args, on_done)
  if use_biome(project.current_dirname()) then
    return vim.notify("Biome project; use Biome instead.", vim.log.levels.INFO)
  end
  local frames = vim.split("⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏", " ")
  local idx, nid, timer = 1, nil, vim.uv.new_timer()
  local function show(msg, lvl, timeout)
    nid = vim.notify(msg, lvl or vim.log.levels.INFO, { timeout = timeout, replace = nid })
  end
  local function finish(msg, lvl, timeout)
    if timer and not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    show(msg, lvl, timeout or 3000)
  end
  show("⠋ Running eslint --fix...", nil, false)
  if timer then
    timer:start(
      100,
      100,
      vim.schedule_wrap(function()
        idx = (idx % #frames) + 1
        show(frames[idx] .. " Running eslint --fix...", nil, false)
      end)
    )
  end
  local cmd = vim.list_extend({ "eslint", "--fix", "./src", "--ext", "js,jsx,ts,tsx" }, extra_args)
  if
    not pcall(
      vim.system,
      cmd,
      { text = true },
      vim.schedule_wrap(function(res)
        on_done(res, finish)
      end)
    )
  then
    finish("✗ Failed to start ESLint job", vim.log.levels.ERROR)
  end
end

local function eslint_fix()
  run_eslint({}, function(res, finish)
    local out = (res.stdout or "") .. (res.stderr or "")
    local any = out:match("%S") ~= nil
    finish(any and ("✓ ESLint --fix completed with output:\n" .. out) or ok_msg, nil, any and 5000 or 3000)
  end)
end

local function eslint_fix_trouble()
  local ok, trouble = pcall(require, "trouble")
  if not ok then
    return vim.notify("Trouble plugin not available", vim.log.levels.ERROR)
  end
  run_eslint({ "--format", "json" }, function(res, finish)
    if (res.stderr or ""):match("%S") then
      vim.notify("ESLint warnings:\n" .. res.stderr, vim.log.levels.WARN, { timeout = 5000 })
    end
    local out = res.stdout or ""
    if not out:match("%S") then
      trouble.close()
      return finish(ok_msg .. " No issues found.")
    end
    local start = out:find("%[")
    local decoded, results = pcall(vim.json.decode, start and out:sub(start) or out)
    if not decoded then
      finish("✗ Could not parse ESLint JSON output", vim.log.levels.ERROR)
      return vim.notify("Raw output:\n" .. out, vim.log.levels.ERROR)
    end
    local items = {}
    for _, f in ipairs(results) do
      for _, m in ipairs(f.messages or {}) do
        items[#items + 1] = {
          filename = f.filePath,
          lnum = m.line or 1,
          col = m.column or 1,
          text = m.message,
          type = m.severity == 2 and "E" or "W",
          nr = m.ruleId and ("[" .. m.ruleId .. "]") or nil,
        }
      end
    end
    trouble.close()
    vim.fn.setqflist(items, "r")
    if #items > 0 then
      trouble.open("qflist")
    end
    finish(
      #items > 0 and ("✓ ESLint --fix completed. %d issues found."):format(#items) or (ok_msg .. " No issues found.")
    )
  end)
end

local function biome_cond(want)
  return function(ctx)
    return use_biome(ctx.dirname) == want
  end
end

return {
  "mfussenegger/nvim-lint",
  optional = true,
  init = function()
    vim.api.nvim_create_user_command("EslintFix", eslint_fix, { desc = "Run eslint --fix" })
    vim.api.nvim_create_user_command("EslintFixTrouble", eslint_fix_trouble, { desc = "Run eslint --fix in Trouble" })
  end,
  opts = function(_, opts)
    opts.linters_by_ft = opts.linters_by_ft or {}
    for _, ft in ipairs(js_fts) do
      opts.linters_by_ft[ft] = { "biomejs", "eslint_d" }
    end
    opts.linters_by_ft.yaml = {}
    local md_cfg = function()
      return project.find_markdownlint_config(project.current_dirname())
    end
    opts.linters = vim.tbl_deep_extend("force", opts.linters or {}, {
      biomejs = { condition = biome_cond(true) },
      eslint_d = { condition = biome_cond(false) },
      ["markdownlint-cli2"] = { args = { "-", "--config", md_cfg } },
    })
  end,
  keys = {
    { "<leader>cl", "<cmd>lua require('lint').try_lint()<cr>", mode = { "n", "v" }, desc = "Lint current file" },
    { "<leader>cL", eslint_fix_trouble, ft = js_fts, desc = "Lint entire codebase" },
  },
}
