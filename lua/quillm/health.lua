local M = {}

function M.check()
  local quillm = require("quillm")
  local config = require("quillm.config")
  vim.health.start("quillm")

  -- pcall: a broken user opts.record_cmd/transcribe_cmd should show up as a
  -- health error, not crash the whole report.
  local rec_ok, rec = pcall(quillm.record_cmd, "/dev/null")
  if not rec_ok then
    vim.health.error("opts.record_cmd raised an error: " .. tostring(rec))
  elseif rec then
    vim.health.ok(("recorder found: %s"):format(rec[1]))
  else
    vim.health.error(
      "no audio recorder found",
      "Install one of: ffmpeg, alsa-utils (arecord), pipewire-utils (pw-record), sox — or set opts.record_cmd."
    )
  end

  local trans_ok, trans = pcall(quillm.transcribe_cmd, "/dev/null")
  if not trans_ok then
    vim.health.error("opts.transcribe_cmd raised an error: " .. tostring(trans))
  elseif trans then
    vim.health.ok(("transcriber found: %s"):format(trans[1]))
  else
    vim.health.error("whisper-cli not found", "Run :Quillm install, or set opts.transcribe_cmd.")
  end

  if not config.opts.transcribe_cmd then
    if vim.fn.filereadable(config.opts.model) == 1 then
      vim.health.ok("whisper model found: " .. config.opts.model)
    elseif config.opts.model == config.default_model then
      vim.health.warn("whisper model not downloaded yet", "It downloads automatically on first use (148 MB).")
    else
      vim.health.error(
        "whisper model not found: " .. config.opts.model,
        "Download one with whisper.cpp's models/download-ggml-model.sh and point opts.model at it."
      )
    end
  end

  if config.opts.register == "+" then
    if vim.fn.has("clipboard") == 1 then
      vim.health.ok("clipboard support available")
    else
      vim.health.warn(
        "no clipboard provider detected",
        "Install xclip (X11) or wl-clipboard (Wayland) so the + register reaches the system clipboard."
      )
    end
  end
end

return M
