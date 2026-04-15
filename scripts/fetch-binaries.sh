#!/usr/bin/env bash
# Downloads arm64 yt-dlp and ffmpeg into Sources/Mp3DuBloader/Resources/Binaries/
# Run from repo root. Requires curl and unzip/tar.

set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${ROOT}/Sources/Mp3DuBloader/Resources/Binaries"
mkdir -p "$BIN"

echo "Fetching yt-dlp (macOS standalone)…"
YTDLP_URL="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos"
curl -fsSL -o "$BIN/yt-dlp_macos" "$YTDLP_URL"
chmod +x "$BIN/yt-dlp_macos"

echo "Fetching ffmpeg (Evermeet build)…"
# Evermeet provides signed-ish builds; URL may change — verify on https://evermeet.cx/ffmpeg/
FFMPEG_URL="https://evermeet.cx/ffmpeg/getrelease/ffmpeg/zip"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL -o "$TMP/ffmpeg.zip" "$FFMPEG_URL"
unzip -q "$TMP/ffmpeg.zip" -d "$TMP"
cp "$TMP/ffmpeg" "$BIN/ffmpeg"
chmod +x "$BIN/ffmpeg"

echo "Done. Binaries in: $BIN"
