local M = {}

function M.check()
  local quillm = require("quillm")
  vim.health.start("quillm")

  local rec = quillm.record_cmd("/dev/null")
  if rec then
    vim.health.ok(("recorder found: %s"):format(rec[1]))
  else
    vim.health.error(
      "no audio recorder found",
      "Install one of: ffmpeg, alsa-utils (arecord), pipewire-utils (pw-record), sox — or set opts.record_cmd."
    )
  end

  local trans = quillm.transcribe_cmd("/dev/null")
  if trans then
    vim.health.ok(("transcriber found: %s"):format(trans[1]))
  else
    vim.health.error("whisper-cli not found", "Run :Quillm install, or set opts.transcribe_cmd.")
  end

  if not quillm.opts.transcribe_cmd then
    if vim.fn.filereadable(quillm.opts.model) == 1 then
      vim.health.ok("whisper model found: " .. quillm.opts.model)
    elseif quillm.opts.model == vim.fn.stdpath("data") .. "/quillm/ggml-base.en.bin" then
      vim.health.warn("whisper model not downloaded yet", "It downloads automatically on first use (148 MB).")
    else
      vim.health.error(
        "whisper model not found: " .. quillm.opts.model,
        "Download one with whisper.cpp's models/download-ggml-model.sh and point opts.model at it."
      )
    end
  end

  if quillm.opts.register == "+" then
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
