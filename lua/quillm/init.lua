local config = require("quillm.config")
local recorder = require("quillm.recorder")
local transcriber = require("quillm.transcriber")
local notify = require("quillm.util").notify

local M = {}

---@type quillm.Opts Active configuration; replaced by M.setup().
M.opts = config.opts

---@class quillm.Recording
---@field wav string
---@field stopped boolean
---@field cancelled boolean
---@field handle vim.SystemObj

---@type quillm.Recording?
local recording = nil

---@return boolean
function M.is_recording()
  return recording ~= nil
end

-- For statuslines: require("quillm").status()
function M.status()
  return recording and "● REC" or ""
end

---Recorder argv (opts.record_cmd override, or auto-detected).
---@param wav string
---@return string[]? argv nil if no recorder is installed
function M.record_cmd(wav)
  return recorder.cmd(wav)
end

---Transcriber argv (opts.transcribe_cmd override, or whisper-cli).
---@param wav string
---@return string[]? argv nil if whisper-cli is not installed
function M.transcribe_cmd(wav)
  return transcriber.cmd(wav)
end

function M.start()
  if recording then
    return
  end
  local wav = vim.fn.tempname() .. ".wav"
  local cmd = recorder.cmd(wav)
  if not cmd then
    notify(
      "No recorder found. Install one of: " .. table.concat(recorder.order, ", "),
      vim.log.levels.ERROR
    )
    return
  end
  local rec = { wav = wav, stopped = false, cancelled = false }
  local ok, handle_or_err = pcall(vim.system, cmd, {}, function(out)
    vim.schedule(function()
      if recording ~= rec then
        return
      end
      recording = nil
      vim.cmd.redrawstatus()
      if rec.cancelled then
        os.remove(wav)
        notify("Recording cancelled.")
      elseif rec.stopped then
        -- Recorders exit non-zero when interrupted; that's the normal stop
        -- path, so don't gate on exit code here.
        transcriber.run(wav)
      else
        os.remove(wav)
        notify(
          "Recorder exited unexpectedly (code " .. out.code .. "): " .. vim.trim(out.stderr or ""),
          vim.log.levels.ERROR
        )
      end
    end)
  end)
  if not ok then
    notify("Could not start recorder: " .. handle_or_err, vim.log.levels.ERROR)
    return
  end
  rec.handle = handle_or_err
  recording = rec
  vim.cmd.redrawstatus()
  notify("Recording… (toggle again to transcribe)")
end

function M.stop()
  if not recording then
    return
  end
  recording.stopped = true
  -- SIGINT, not SIGTERM: recorders finalize the WAV header on SIGINT,
  -- matching a Ctrl-C in a terminal.
  recording.handle:kill("sigint")
end

function M.cancel()
  if not recording then
    return
  end
  recording.cancelled = true
  recording.handle:kill("sigint")
end

function M.toggle()
  if recording then
    M.stop()
  else
    M.start()
  end
end

-- Provision whisper-cli + model via scripts/install.sh (also usable as a
-- lazy.nvim build hook).
function M.install()
  local src = debug.getinfo(1, "S").source:sub(2)
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(src)))
  local script = root .. "/scripts/install.sh"
  notify("Installing quillm dependencies (this can take a few minutes)…")
  vim.system({ "bash", script }, { text = true }, function(out)
    vim.schedule(function()
      if out.code == 0 then
        notify("quillm is ready.")
      else
        notify(
          "Install failed: " .. vim.trim((out.stderr or "") .. " " .. (out.stdout or "")),
          vim.log.levels.ERROR
        )
      end
    end)
  end)
end

---@param opts quillm.Opts|table|nil
function M.setup(opts)
  config.set(opts)
  M.opts = config.opts

  vim.api.nvim_create_user_command("Quillm", function(cmd)
    local action = cmd.args ~= "" and cmd.args or "toggle"
    if M[action] and action ~= "setup" then
      M[action]()
    else
      notify("Unknown action: " .. action, vim.log.levels.ERROR)
    end
  end, {
    nargs = "?",
    complete = function()
      return { "toggle", "start", "stop", "cancel", "install" }
    end,
    desc = "quillm: dictate to clipboard",
  })

  if M.opts.keymap then
    vim.keymap.set("n", M.opts.keymap, M.toggle, { desc = "Quillm: toggle dictation" })
  end
end

return M
