local config = require("quillm.config")
local util = require("quillm.util")

local M = {}

-- 16 kHz mono signed 16-bit everywhere: the format whisper expects.
local cmds = {
  arecord = function(wav)
    return { "arecord", "-q", "-f", "S16_LE", "-r", "16000", "-c", "1", wav }
  end,
  ["pw-record"] = function(wav)
    return { "pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", wav }
  end,
  ffmpeg = function(wav)
    local input = util.is_mac and { "-f", "avfoundation", "-i", ":default" }
      or { "-f", "pulse", "-i", "default" }
    local cmd = { "ffmpeg", "-hide_banner", "-loglevel", "error" }
    vim.list_extend(cmd, input)
    vim.list_extend(cmd, { "-ar", "16000", "-ac", "1", wav })
    return cmd
  end,
  sox = function(wav)
    return { "sox", "-q", "-d", "-r", "16000", "-c", "1", "-b", "16", wav }
  end,
}

-- Preference order of auto-detected recorders for this platform.
M.order = util.is_mac and { "ffmpeg", "sox" } or { "arecord", "pw-record", "ffmpeg", "sox" }

---Recorder argv for a wav path: the opts.record_cmd override, or the first
---installed recorder from M.order.
---@param wav string
---@return string[]? argv nil if no recorder is installed
function M.cmd(wav)
  if config.opts.record_cmd then
    return config.opts.record_cmd(wav)
  end
  for _, name in ipairs(M.order) do
    if vim.fn.executable(name) == 1 then
      return cmds[name](wav)
    end
  end
  return nil
end

return M
