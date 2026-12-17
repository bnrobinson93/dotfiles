local M = {}

function M.find_config(dirname, matcher, package_key)
  return dirname
    and vim.fs.root(dirname, function(name, path)
      if package_key and name == "package.json" then
        local ok, lines = pcall(vim.fn.readfile, vim.fs.joinpath(path, name))
        local ok_j, pkg = false, nil
        if ok then
          ok_j, pkg = pcall(vim.json.decode, table.concat(lines, "\n"))
        end
        return ok_j and type(pkg) == "table" and pkg[package_key] ~= nil
      end
      if type(matcher) == "function" then
        return matcher(name)
      end
      return vim.tbl_contains(matcher, name)
    end)
end

function M.has_tool_config(dir, tool, pkg_key)
  return M.find_config(dir, function(n)
    return n == "." .. tool .. "rc"
      or n:match("^%." .. tool .. "rc%.") ~= nil
      or n:match("^" .. tool .. "%.config%.") ~= nil
  end, pkg_key) ~= nil
end

function M.current_dirname()
  local name = vim.api.nvim_buf_get_name(0)
  return name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()
end

function M.find_biome_config(dirname)
  return M.find_config(dirname, { "biome.json", "biome.jsonc" })
end

function M.find_markdownlint_config(dirname)
  return vim.fs.find(function(n)
    return n:match("^%.markdownlint%.%w+$") ~= nil or n:match("^%.markdownlint%-cli2%.%w+$") ~= nil
  end, { path = dirname, upward = true })[1] or (vim.fn.stdpath("config") .. "/lua/plugins/fallback-config/markdownlint-cli2.jsonc")
end

return M
