---@class quillm.Opts
---@field keymap string|false Toggle-recording mapping; false to define your own.
---@field register string Register to write the transcription to ("+" = system clipboard).
---@field model string Path to a whisper.cpp ggml model.
---@field language string Spoken language as an ISO 639-1 code, or "auto".
---@field translate boolean Translate the transcription to English.
---@field record_cmd? fun(wav: string): string[] Overrides recorder auto-detection.
---@field transcribe_cmd? fun(wav: string): string[] Overrides the whisper-cli default.
---@field notify boolean Progress notifications via vim.notify.

local M = {}

M.data_dir = vim.fn.stdpath("data") .. "/quillm"
M.default_model = M.data_dir .. "/ggml-base.en.bin"
M.model_url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin"

---@type quillm.Opts
M.defaults = {
  -- Toggle recording. Set to false to define your own mapping.
  keymap = "<leader>q",
  -- Register to write the transcription to ("+" = system clipboard).
  register = "+",
  -- Path to a whisper.cpp ggml model. The default is auto-downloaded on
  -- first use if missing.
  model = M.default_model,
  -- Spoken language as an ISO 639-1 code ("nl", "de", …), or "auto" to
  -- detect per recording. Anything but "en" needs a multilingual model
  -- (one without ".en" in the name).
  language = "en",
  -- Translate the transcription to English. Whisper's only translation
  -- target is English; also needs a multilingual model.
  translate = false,
  -- function(wav_path) -> argv table. Overrides recorder auto-detection.
  record_cmd = nil,
  -- function(wav_path) -> argv table printing the transcript on stdout.
  -- Overrides the whisper-cli default.
  transcribe_cmd = nil,
  notify = true,
}

---@type quillm.Opts
M.opts = vim.deepcopy(M.defaults)

---@param opts quillm.Opts|table|nil
function M.set(opts)
  M.opts = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

return M
