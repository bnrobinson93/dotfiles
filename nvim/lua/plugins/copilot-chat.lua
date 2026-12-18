local timers = {}

local function stop_timer(id)
  local t = timers[id]
  if t and not t:is_closing() then
    t:stop()
    t:close()
  end
  timers[id] = nil
end

local function check_handles(client_id)
  local active = vim.lsp.get_client_by_id(client_id)
  if not (active and active.rpc and active.rpc.pid) then
    return stop_timer(client_id)
  end
  vim.system({ "lsof", "-p", tostring(active.rpc.pid) }, {}, function(res)
    local count = select(2, (res.stdout or ""):gsub("\n", ""))
    if count > 100 then
      vim.schedule(function()
        vim.notify("Copilot: Restarting language server (handle leak detected: " .. count .. ")", vim.log.levels.WARN)
        stop_timer(client_id)
        vim.lsp.stop_client(client_id)
      end)
    end
  end)
end

local function attach_watchdog(client, bufnr)
  stop_timer(client.id)
  local timer = vim.uv.new_timer()
  if not timer then
    return
  end
  timers[client.id] = timer
  local ms = 30 * 60 * 1000
  local tick = vim.schedule_wrap(function()
    check_handles(client.id)
  end)
  timer:start(ms, ms, tick)
  vim.api.nvim_create_autocmd("LspDetach", {
    buffer = bufnr,
    callback = function(ev)
      if ev.data and ev.data.client_id == client.id then
        stop_timer(client.id)
        return true
      end
    end,
  })
end

return {
  {
    "zbirenbaum/copilot.lua",
    opts = {
      filetypes = { markdown = false },
      server_opts_overrides = {
        settings = { advanced = { timeout = 10000 } },
        flags = { debounce_text_changes = 500, allow_incremental_sync = false },
        on_attach = attach_watchdog,
      },
    },
  },
  {
    "CopilotC-Nvim/CopilotChat.nvim",
    opts = {
      highlight_headers = false,
      separator = "---",
      error_header = "> [!ERROR] Error",
      sticky = {
        "#buffer",
        "#system:`fd --full-path $(git rev-parse --show-toplevel) --type f --exclude .git --exclude node_modules`",
      },
      selection = function(source)
        local sel = require("CopilotChat.selection")
        return sel.visual(source) or sel.line(source)
      end,
      insert_at_end = false,
      prompts = {
        Help = {
          description = "Talk with me like a senior developer",
          system_prompt = "You are now my senior developer partner. I have some problems that are holding me up.Think through this and before responding with a fix, ask me some questions to better understand how to solve the issue. Unless you have full context of the issue, you should ask clarifying questions before attempting to answer or providing any suggesetions. While being respectful, treat me with some level of hesitency and assume I have no idea what I am talking about unless I tell you otherwise. That is, feel free to tell me I am wrong if you find that I am wrong.",
          prompt = [[
        > **BLUF:**
        > __INSERT OVERALL GOAL__
        > Think through this and before responding with a fix, ask me some questions to better understand how to solve the issue

        > **CURRENT SITUATION**:
        > - What I'm trying to achieve: [Specific goal]
        > - What I've already tried: [Previous attempts]
        > - What's blocking me: [Specific problem]
        > - Success criteria: [What good looks like]

        > **PROJECT CONTEXT**:
        > - What I'm building: [Specific description]
        > - Tech stack: [Exact versions]
        > - User base: [Who uses this]
        > - Timeline: [Deadines and constraints]

        > **AUDIENCE**: 
        > **LIMITATIONS**: 
        > **EXPECTED OUTCOME**: 
      ]],
        },
      },
    },
  },
}
