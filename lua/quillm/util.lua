local config = require("quillm.config")

local M = {}

M.is_mac = vim.uv.os_uname().sysname == "Darwin"

---Single line, bounded width: multiline or wrapping messages trigger
---Neovim's hit-enter prompt with the default vim.notify.
---@param msg string
---@param level integer?
function M.notify(msg, level)
  if not config.opts.notify then
    return
  end
  msg = msg:gsub("%s*\n%s*", " ")
  if vim.fn.strchars(msg) > 72 then
    msg = vim.fn.strcharpart(msg, 0, 71) .. "…"
  end
  vim.notify(msg, level or vim.log.levels.INFO, { title = "quillm" })
end

return M
