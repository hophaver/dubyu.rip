# Mp3DuBloader

Small **macOS** (Apple Silicon–friendly) SwiftUI app that:

1. Loads a **public** **Spotify** or **Apple Music** playlist from a **share URL** (no user login in the app).
2. Lets you pick **output folder** and **audio format**.
3. Resolves each track to a best-effort web match and downloads audio with **yt-dlp** + **ffmpeg** (not from Spotify/Apple directly).
4. **Skips** tracks that already exist in the folder, matching **artist + title** case-insensitively (tags first, then `Artist - Title.ext` filenames).

**V1 limits:** private playlists, in-app API key UI, and App Store distribution are out of scope. Spotify and Apple only expose **metadata** via their APIs; audio comes from yt-dlp’s sources.

## Requirements

- macOS **14** or newer (SwiftPM target).
- **Xcode 15+** or Swift toolchain with SwiftUI.
- [Spotify Developer](https://developer.spotify.com/dashboard) **Client ID** and **Client Secret** (Client Credentials — for **public** playlists only).
- [Apple MusicKit key](https://developer.apple.com/documentation/musickit) (`.p8`), **Key ID**, and **Team ID** for catalog API access.
- **yt-dlp** and **ffmpeg** on `PATH` **or** copied into `Sources/Mp3DuBloader/Resources/Binaries/` (see below).

## Secrets (local only, not committed)

Do **not** commit real credentials. Choose one:

### Environment variables

- `SPOTIFY_CLIENT_ID`, `SPOTIFY_CLIENT_SECRET`
- `APPLE_MUSIC_TEAM_ID`, `APPLE_MUSIC_KEY_ID`
- `APPLE_MUSIC_PRIVATE_KEY_PEM` **or** `APPLE_MUSIC_PRIVATE_KEY_PATH` (path to `.p8` file)

### `Secrets.plist` in the app bundle

1. Copy `Secrets.example.plist` to `Sources/Mp3DuBloader/Resources/Secrets.plist`.
2. Fill in values. `Secrets.plist` is gitignored when placed at repo root **or** under `Sources/.../Resources/` — add an ignore rule if you put it under Resources:

```bash
cp Secrets.example.plist Sources/Mp3DuBloader/Resources/Secrets.plist
# edit Secrets.plist, then build (SwiftPM copies Resources)
```

Alternatively keep `Secrets.plist` only in your **DerivedData** build folder by copying after build; the app also checks `Bundle.main` when run from Xcode.

## Bundled yt-dlp and ffmpeg

Either install via Homebrew (`brew install yt-dlp ffmpeg`) or run:

```bash
chmod +x scripts/fetch-binaries.sh
./scripts/fetch-binaries.sh
```

The app looks for `yt-dlp_macos` or `yt-dlp`, then `ffmpeg`, inside `Resources/Binaries/`, then `/opt/homebrew/bin` and `/usr/local/bin`.

**Note:** Third-party download URLs in `scripts/fetch-binaries.sh` can change; verify links if the script fails.

## Build and run

```bash
swift build
swift run Mp3DuBloader
```

Or open `Package.swift` in Xcode, select the **Mp3DuBloader** scheme, and run.

## Usage

1. Pick **Spotify** or **Apple Music**.
2. Paste a **public** playlist URL (full `open.spotify.com/.../playlist/...` or `music.apple.com/.../playlist/.../pl....`).
3. **Load playlist**.
4. Choose **format** and **folder**.
5. **Download**. Progress shows **`completed / total`** (each track counted once: skipped, downloaded, or failed).

## Signing and notarization

This is a **developer tool** using subprocesses; it is **not** aimed at the Mac App Store. For distribution outside your machine, use your **Developer ID** to sign the built binary or wrap it in an `.app`, then **notarize** according to Apple’s current documentation. Hardened Runtime may require extra entitlements for unsigned helper binaries; prefer signed ffmpeg/yt-dlp builds when possible.

## Legal

You are responsible for complying with Spotify, Apple, YouTube, and other platforms’ terms and with copyright law. This app is a thin UI over public playlist metadata and yt-dlp.
