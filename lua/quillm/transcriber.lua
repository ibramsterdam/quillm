local config = require("quillm.config")
local notify = require("quillm.util").notify

local M = {}

-- Bundled binary (installed by scripts/install.sh) wins over PATH.
local function whisper_bin()
  local bundled = config.data_dir .. "/bin/whisper-cli"
  if vim.fn.executable(bundled) == 1 then
    return bundled
  end
  if vim.fn.executable("whisper-cli") == 1 then
    return "whisper-cli"
  end
  return nil
end

---Transcriber argv for a wav path: the opts.transcribe_cmd override, or
---whisper-cli with the configured model.
---@param wav string
---@return string[]? argv nil if whisper-cli is not installed
function M.cmd(wav)
  if config.opts.transcribe_cmd then
    return config.opts.transcribe_cmd(wav)
  end
  local bin = whisper_bin()
  if not bin then
    return nil
  end
  local cmd = { bin, "-m", config.opts.model, "-f", wav, "-nt", "-np", "-l", config.opts.language }
  if config.opts.translate then
    table.insert(cmd, "-tr")
  end
  return cmd
end

-- Callbacks waiting on the in-flight model download; nil when idle. Keeps a
-- second transcription from racing a concurrent curl onto the same file.
local waiters = nil

---Auto-download the default model on first use, then call cb(true).
---Calls cb(false) if the model can't be provisioned.
---@param cb fun(ok: boolean)
local function ensure_model(cb)
  if config.opts.transcribe_cmd or vim.fn.filereadable(config.opts.model) == 1 then
    return cb(true)
  end
  if config.opts.model ~= config.default_model then
    notify("Model not found: " .. config.opts.model, vim.log.levels.ERROR)
    return cb(false)
  end
  if waiters then
    table.insert(waiters, cb)
    return
  end
  waiters = { cb }
  notify("First run: downloading whisper model (148 MB, one time)…")
  vim.fn.mkdir(config.data_dir, "p")
  local model = config.opts.model
  vim.system({ "curl", "-fsSL", "-o", model .. ".part", config.model_url }, { text = true }, function(out)
    vim.schedule(function()
      local cbs = waiters
      waiters = nil
      local ok = out.code == 0
      if ok then
        os.rename(model .. ".part", model)
        notify("Model downloaded.")
      else
        os.remove(model .. ".part")
        notify("Model download failed: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
      end
      for _, waiter in ipairs(cbs) do
        waiter(ok)
      end
    end)
  end)
end

---Strip whisper's non-speech annotations: [BLANK_AUDIO], (keyboard
---clicking), *music*. Bracketed tokens are removed anywhere; a transcript
---that is only an annotation is treated as silence.
---@param text string
---@return string
function M.clean(text)
  text = vim.trim(text:gsub("%[[%u_ ]+%]", ""))
  if text:match("^%b()$") or text:match("^%*[^*]*%*$") then
    return ""
  end
  return text
end

---Transcribe a recorded wav into the configured register, then delete it.
---@param wav string
function M.run(wav)
  local cmd = M.cmd(wav)
  if not cmd then
    os.remove(wav)
    notify("whisper-cli not found. Run :Quillm install", vim.log.levels.ERROR)
    return
  end
  ensure_model(function(ok)
    if not ok then
      os.remove(wav)
      return
    end
    notify("Transcribing…")
    vim.system(cmd, { text = true }, function(out)
      vim.schedule(function()
        os.remove(wav)
        if out.code ~= 0 then
          notify("Transcription failed: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
          return
        end
        local text = M.clean(vim.trim(out.stdout or ""))
        if text == "" then
          notify("Heard nothing.", vim.log.levels.WARN)
          return
        end
        vim.fn.setreg(config.opts.register, text)
        notify(('Done! → "%s"'):format(text))
      end)
    end)
  end)
end

return M
