#!/usr/bin/env bash
# Provisions quillm's dependencies: whisper-cli and the default model.
# Idempotent — safe to re-run. Used as a lazy.nvim build hook and by
# :Quillm install.
set -euo pipefail

DATA="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/quillm"
BIN_DIR="$DATA/bin"
MODEL="$DATA/ggml-base.en.bin"
MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin"

have() { command -v "$1" >/dev/null 2>&1; }

mkdir -p "$BIN_DIR"

# --- whisper-cli ------------------------------------------------------------
if have whisper-cli || [ -x "$BIN_DIR/whisper-cli" ]; then
  echo "quillm: whisper-cli already installed"
elif have brew; then
  echo "quillm: installing whisper-cpp via Homebrew…"
  brew install whisper-cpp
elif have cmake && { have cc || have gcc || have clang; }; then
  echo "quillm: building whisper.cpp from source (a few minutes, one time)…"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  git clone --quiet --depth 1 https://github.com/ggml-org/whisper.cpp "$tmp/whisper.cpp"
  cmake -S "$tmp/whisper.cpp" -B "$tmp/whisper.cpp/build" -DCMAKE_BUILD_TYPE=Release >/dev/null
  jobs="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
  cmake --build "$tmp/whisper.cpp/build" -j "$jobs" --target whisper-cli >/dev/null
  cp "$tmp/whisper.cpp/build/bin/whisper-cli" "$BIN_DIR/"
  echo "quillm: whisper-cli installed to $BIN_DIR"
else
  echo "quillm: cannot provision whisper-cli automatically." >&2
  echo "Install Homebrew, or cmake + a C compiler, then run :Quillm install." >&2
  exit 1
fi

# --- model ------------------------------------------------------------------
if [ -f "$MODEL" ]; then
  echo "quillm: model already downloaded"
else
  echo "quillm: downloading base.en model (148 MB)…"
  curl -fSL --progress-bar -o "$MODEL.part" "$MODEL_URL"
  mv "$MODEL.part" "$MODEL"
  echo "quillm: model installed to $MODEL"
fi

# --- recorder (advisory only) -----------------------------------------------
if ! have arecord && ! have pw-record && ! have ffmpeg && ! have sox; then
  echo "quillm: WARNING — no audio recorder found." >&2
  echo "Install one: ffmpeg (macOS/Linux), alsa-utils, pipewire-utils, or sox." >&2
fi

echo "quillm: ready"
