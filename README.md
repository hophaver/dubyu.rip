# dubyu.rip

macOS SwiftUI app: paste a **playlist**, a **DJ set / mix link** or a **tracklist**, get the tracks as audio files with **key and BPM** for every track.

## What it does

- **One input, auto-detected**
  - Spotify / Apple Music / SoundCloud playlists (public share links).
  - DJ sets and mixes: any link yt-dlp supports (YouTube, SoundCloud uploads, Mixcloud, …). Short single uploads load as one track; YouTube/other playlists load their entries.
  - Pasted tracklist text: one track per line, `0:00 Artist - Title` or just `Artist - Title`.
- **DJ set → tracklist**, in this order:
  1. video chapters,
  2. timestamped lines in the description (`00:00 Artist - Title`, `1:02:03 …`, `[12:34] …`, trailing timestamps; numbering, `w/`, `[Label]`, `[FREE DL]` and emoji are cleaned),
  3. otherwise a plain-text editor prefilled with the description so you can fix it.
  Edit any tracklist with the pencil button. Tracks download into a subfolder named after the set. **Full set** saves the whole mix as one file.
- **Downloads**: each track is resolved with a yt-dlp search (cached), downloaded with yt-dlp + ffmpeg, 3 at a time. Per-track cancel / retry / “wrong match, find another”. Files already in the folder (tags or `Artist - Title.ext`) are skipped.
- **Key + BPM** for every file on disk, computed offline: bundled ffmpeg decodes 150 s to mono 22.05 kHz PCM, then Swift (Accelerate) estimates
  - BPM from a spectral-flux onset envelope → autocorrelation → comb-scored tempo candidates in 70–180 BPM,
  - key from STFT chroma correlated with Krumhansl–Schmuckler profiles, shown as `Am` plus Camelot (`8A`).
  Results are cached in `~/Library/Application Support/dubyu.rip/analysis-cache.json` (keyed by path + mtime + size).
- **cobalt** (optional): fallback when yt-dlp fails, and for links yt-dlp can’t read. Settings → Cobalt: instance URL and optional `Api-Key` / `Bearer` token. The hosted `api.cobalt.tools` requires a browser Turnstile session (`error.api.auth.jwt.missing`), so point it at your own instance ([run an instance](https://github.com/imputnet/cobalt/blob/main/docs/run-an-instance.md)).
- Audio converter, removable-drive detection, onboarding tour, GitHub updater.

## Add to Spotify

Prepares files for Spotify's own **Import to Library**; you do the import yourself. Use **Add to Spotify** on a track, **Add all to Spotify** for the queue, or the arrow next to **Set saved** for a full set.

1. With Spotify credentials set, each track is looked up in Spotify's catalogue first (not for full sets). For every match you choose: save the Spotify version, or upload yours.
2. Files are copied to `~/Music/dubyu.rip Spotify Import/Batch-…`. MP3, M4A and AAC keep their audio as it is; everything else becomes a 320 kbps MP3. Your originals are never touched, and the next batch removes the previous copies.
3. Spotify and Finder open, and the folder path is on the clipboard. In Spotify: Create > Import to Library > Import, press ⌘⇧G, paste, select all, Open.

Spotify is [rolling the import out gradually](https://support.spotify.com/us/article/importing-local-files/) and caps it by hours of audio, so the option can be missing on your account.

## Requirements

- macOS 14+, Swift 5.9+ / Xcode 15+.
- `yt-dlp` and `ffmpeg` in `Sources/dubyu.rip/Resources/Binaries/` (`./scripts/fetch-binaries.sh`) or on `PATH` (`brew install yt-dlp ffmpeg`).
- Spotify: Client ID + Secret (Client Credentials, public playlists). Apple Music: MusicKit key (`.p8`), Key ID, Team ID. Enter them in Settings → Sources, or via env vars `SPOTIFY_CLIENT_ID`, `SPOTIFY_CLIENT_SECRET`, `APPLE_MUSIC_TEAM_ID`, `APPLE_MUSIC_KEY_ID`, `APPLE_MUSIC_PRIVATE_KEY_PEM` / `APPLE_MUSIC_PRIVATE_KEY_PATH`. Never commit them.

## Build

```bash
swift test          # unit tests (parsing, analysis, cobalt client, …)
./build.sh          # build/dubyu.rip.app + build/dubyu.rip.zip
swift run dubyu.rip # run from source
```

## Legal

You are responsible for complying with the terms of the services you download from and with copyright law.
