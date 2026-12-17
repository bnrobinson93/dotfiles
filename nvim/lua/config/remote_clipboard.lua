local M = {}

local function ancestor_named(name)
  local pid = vim.fn.getpid()
  for _ = 1, 16 do
    local ok, status = pcall(vim.fn.readfile, "/proc/" .. pid .. "/status")
    pid = ok and tonumber(table.concat(status, "\n"):match("\nPPid:%s+(%d+)"))
    if not pid or pid <= 1 then
      return false
    end
    local ok_c, comm = pcall(vim.fn.readfile, "/proc/" .. pid .. "/comm")
    if ok_c and (comm[1] or ""):find(name, 1, true) then
      return true
    end
  end
  return false
end

function M.setup()
  local env = vim.env
  if not (env.TMUX or env.SSH_TTY or env.SSH_CONNECTION or env.HERDR_PANE_ID or ancestor_named("herdr")) then
    return
  end
  local osc52 = require("vim.ui.clipboard.osc52")
  local has_wl = env.WAYLAND_DISPLAY and vim.fn.executable("wl-copy") == 1 and vim.fn.executable("wl-paste") == 1

  local function copy(reg)
    local emit = osc52.copy(reg)
    local cmd = { "wl-copy", "--sensitive", "--type", "text/plain", reg == "*" and "--primary" or nil }
    return function(lines)
      if has_wl then
        vim.fn.system(cmd, lines)
      end
      if vim.g.omarchy_remote_clipboard_osc52 ~= false then
        emit(lines)
      end
    end
  end

  local function paste(reg)
    local cmd = { "wl-paste", "--no-newline", reg == "*" and "--primary" or nil }
    return not has_wl and osc52.paste(reg)
      or function()
        local lines = vim.fn.systemlist(cmd, "", 1)
        return vim.v.shell_error == 0 and lines or {}
      end
  end

  vim.g.clipboard = {
    name = "OmarchyRemoteClipboard",
    copy = { ["+"] = copy("+"), ["*"] = copy("*") },
    paste = { ["+"] = paste("+"), ["*"] = paste("*") },
    cache_enabled = 0,
  }
end

return M
