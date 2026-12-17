for _, lhs in ipairs({ "H", "L", "<leader>l", "<leader>L", "<leader>K", "<leader>`" }) do
  vim.keymap.del("n", lhs)
end

local map = vim.keymap.set
map("v", "<c-j>", ":m '>+1<CR>==gv=gv", { desc = "Move selection down" })
map("v", "<c-k>", ":m .-2<CR>==gv=gv", { desc = "Move selection up" })
map("n", "J", "mzJ`z", { desc = "Join lines and keep cursor in place" })
map("n", "<C-u>", "<C-u>zz", { desc = "Scroll up half page and center" })
map("n", "<C-d>", "<C-d>zz", { desc = "Scroll down half page and center" })
map("n", "n", "nzzzv", { desc = "Search next and center" })
map("n", "N", "Nzzzv", { desc = "Search previous and center" })
map("x", "<leader>p", [["_dP]], { desc = "Paste without yanking" })
map({ "n", "v" }, "<leader>d", [["_d]], { desc = "Delete without yanking" })
map({ "n", "v" }, "<leader>y", [["+y]], { desc = "Yank to system clipboard" })
map("n", "<leader>Y", [["+Y]], { desc = "Yank entire line to system clipboard" })
map("n", "Q", "<nop>")
map({ "i", "v" }, "<c-o>zz", "<Esc>:norm! zz<CR>i", { desc = "Center vertically in one-shot mode" })

map({ "n", "v" }, "<F5>", function()
  local visual = vim.fn.mode():find("[vV\22]") ~= nil
  local a, b = visual and vim.fn.line("v") or vim.fn.line("."), vim.fn.line(".")
  local s, e = math.min(a, b), math.max(a, b)
  local target = vim.fn.expand("%") .. ":" .. (s == e and s or (s .. "-" .. e))
  local res = vim.system({ "gh", "browse", target }):wait()
  print(res.code ~= 0 and ("Error opening in GitHub: " .. (res.stderr or "")) or ("Opened " .. target .. " in GitHub"))
end, { desc = "Open selection in GitHub" })

map("n", "<C-n>", function()
  require("lazy").load({ plugins = { "obsidian.nvim" } })
  local name = vim.fn.input("Enter title or path (optional): ")
  if not name or name == "" then
    return
  end
  vim.cmd("Obsidian new_from_template " .. name .. " Zettel")
  vim.defer_fn(function()
    vim.cmd("split")
    vim.cmd("Obsidian today")
    vim.defer_fn(function()
      vim.api.nvim_buf_set_lines(0, -1, -1, false, { "[[" .. name .. "]]" })
      vim.cmd("write")
      vim.cmd("close")
      vim.notify("Created note and linked to daily: " .. name)
    end, 300)
  end, 500)
end, { desc = "New Obsidian Note" })
