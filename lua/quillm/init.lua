local M = {}

local data_dir = vim.fn.stdpath("data") .. "/quillm"
local default_model = data_dir .. "/ggml-base.en.bin"
local model_url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin"

local defaults = {
  -- Toggle recording. Set to false to define your own mapping.
  keymap = "<leader>q",
  -- Register to write the transcription to ("+" = system clipboard).
  register = "+",
  -- Path to a whisper.cpp ggml model. The default is auto-downloaded on
  -- first use if missing.
  model = default_model,
  -- function(wav_path) -> argv table. Overrides recorder auto-detection.
  record_cmd = nil,
  -- function(wav_path) -> argv table printing the transcript on stdout.
  -- Overrides the whisper-cli default.
  transcribe_cmd = nil,
  notify = true,
}

M.opts = vim.deepcopy(defaults)

-- { handle = vim.SystemObj, wav = path, stopped = bool, cancelled = bool }
local recording = nil

local is_mac = vim.uv.os_uname().sysname == "Darwin"

local function notify(msg, level)
  if not M.opts.notify then
    return
  end
  -- Single line, bounded width: multiline or wrapping messages trigger
  -- Neovim's hit-enter prompt with the default vim.notify.
  msg = msg:gsub("%s*\n%s*", " ")
  if vim.fn.strchars(msg) > 72 then
    msg = vim.fn.strcharpart(msg, 0, 71) .. "…"
  end
  vim.notify(msg, level or vim.log.levels.INFO, { title = "quillm" })
end

function M.is_recording()
  return recording ~= nil
end

-- For statuslines: require("quillm").status()
function M.status()
  return recording and "● REC" or ""
end

-- 16 kHz mono signed 16-bit everywhere: the format whisper expects.
local recorder_cmds = {
  arecord = function(wav)
    return { "arecord", "-q", "-f", "S16_LE", "-r", "16000", "-c", "1", wav }
  end,
  ["pw-record"] = function(wav)
    return { "pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", wav }
  end,
  ffmpeg = function(wav)
    local input = is_mac and { "-f", "avfoundation", "-i", ":default" }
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

local recorder_order = is_mac and { "ffmpeg", "sox" }
  or { "arecord", "pw-record", "ffmpeg", "sox" }

-- Returns argv table, or nil if no recorder is installed.
function M.record_cmd(wav)
  if M.opts.record_cmd then
    return M.opts.record_cmd(wav)
  end
  for _, name in ipairs(recorder_order) do
    if vim.fn.executable(name) == 1 then
      return recorder_cmds[name](wav)
    end
  end
  return nil
end

-- Bundled binary (installed by scripts/install.sh) wins over PATH.
local function whisper_bin()
  local bundled = data_dir .. "/bin/whisper-cli"
  if vim.fn.executable(bundled) == 1 then
    return bundled
  end
  if vim.fn.executable("whisper-cli") == 1 then
    return "whisper-cli"
  end
  return nil
end

-- Returns argv table, or nil if whisper-cli is not installed.
function M.transcribe_cmd(wav)
  if M.opts.transcribe_cmd then
    return M.opts.transcribe_cmd(wav)
  end
  local bin = whisper_bin()
  if not bin then
    return nil
  end
  return { bin, "-m", M.opts.model, "-f", wav, "-nt", "-np" }
end

-- Auto-download the default model on first use, then call cb.
local function ensure_model(cb)
  if M.opts.transcribe_cmd or vim.fn.filereadable(M.opts.model) == 1 then
    return cb()
  end
  if M.opts.model ~= default_model then
    notify("Model not found: " .. M.opts.model, vim.log.levels.ERROR)
    return
  end
  notify("First run: downloading whisper model (148 MB, one time)…")
  vim.fn.mkdir(data_dir, "p")
  vim.system({ "curl", "-fsSL", "-o", M.opts.model .. ".part", model_url }, { text = true }, function(out)
    vim.schedule(function()
      if out.code ~= 0 then
        os.remove(M.opts.model .. ".part")
        notify("Model download failed: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
        return
      end
      os.rename(M.opts.model .. ".part", M.opts.model)
      notify("Model downloaded.")
      cb()
    end)
  end)
end

local function transcribe(wav)
  local cmd = M.transcribe_cmd(wav)
  if not cmd then
    os.remove(wav)
    notify("whisper-cli not found. Run :Quillm install", vim.log.levels.ERROR)
    return
  end
  ensure_model(function()
    notify("Transcribing…")
    vim.system(M.transcribe_cmd(wav), { text = true }, function(out)
      vim.schedule(function()
        os.remove(wav)
        if out.code ~= 0 then
          notify("Transcription failed: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
          return
        end
        local text = vim.trim(out.stdout or "")
        -- whisper marks non-speech as annotations: [BLANK_AUDIO], (keyboard
        -- clicking), *music*. Strip bracketed tokens anywhere; treat a
        -- transcript that is only an annotation as silence.
        text = vim.trim(text:gsub("%[[%u_ ]+%]", ""))
        if text:match("^%b()$") or text:match("^%*[^*]*%*$") then
          text = ""
        end
        if text == "" then
          notify("Heard nothing.", vim.log.levels.WARN)
          return
        end
        vim.fn.setreg(M.opts.register, text)
        notify(('Done! → "%s"'):format(text))
      end)
    end)
  end)
end

function M.start()
  if recording then
    return
  end
  local wav = vim.fn.tempname() .. ".wav"
  local cmd = M.record_cmd(wav)
  if not cmd then
    notify(
      "No recorder found. Install one of: " .. table.concat(recorder_order, ", "),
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
        transcribe(wav)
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

function M.setup(opts)
  M.opts = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})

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
