<p align="center">
  <img src="docs/icon.png" width="128" alt="Recast icon">
</p>

<h1 align="center">Recast</h1>

<p align="center">
  A simple, free macOS video & audio converter. Drop files in, get the format you need out.<br>
  HAP for media servers and LED shows, plus MP4, MOV, ProRes, AVI, WebM, MKV, WAV, MP3, AAC, FLAC and AIFF.
</p>

<p align="center">
  <a href="https://github.com/JunaidParamberi/recast/releases/latest/download/Recast.zip"><b>⬇︎ Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/JunaidParamberi/recast/releases/latest/download/Recast-Windows.zip"><b>⬇︎ Download for Windows</b></a>
  &nbsp;·&nbsp;
  <a href="docs/USER_GUIDE.md">User guide</a>
  &nbsp;·&nbsp;
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-black">
  <img alt="Windows 10/11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078d4">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-6a3de8">
  <img alt="License GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue">
</p>

---

## Why Recast?

Most converters either need Terminal (FFmpeg) or can't make **HAP**, the codec media servers like **disguise (d3)** play smoothly. Media servers can also be picky about audio: a WAV exported as 24-bit with an "extensible" header is often rejected as a *bad file*. Recast handles all of this with drag and drop, and converts to everyday formats too. The engine (FFmpeg with HAP) is built in, so there's nothing else to install.

## Features

- **Drag & drop** files or whole folders onto the window or the Dock icon
- **One "Convert to" menu** with 17 presets:
  - **Media servers (d3):** HAP .mov + WAV · HAP .mov · WAV for d3 (16-bit)
  - **Video:** MP4 (H.264) · MP4 (H.265/HEVC) · MOV (H.264) · MOV (ProRes 422 HQ) · MOV (ProRes 4444 with alpha) · AVI (MJPEG) · MKV (H.264) · WebM (VP9)
  - **Audio:** WAV 16-bit · WAV 24-bit · AIFF · MP3 320 kbps · AAC (M4A) · FLAC
- **HAP quality:** HAP (standard), HAP Q (best quality) or HAP Alpha (keeps transparency)
- **Audio sample rate:** 48 kHz or 44.1 kHz
- **Your names:** custom name, version tag (e.g. `v3`) and today's date, with a live preview of the result
- **Your folders:** save next to the original or into any folder, with one folder per file if you like
- **Progress you can see:** progress ring, Dock badge, Cancel button, sound and Dock bounce when done
- **Safe:** your original files are never changed or overwritten
- **Updates itself:** when a new version is released, Recast shows *"Recast X.Y.Z is available"* with **Update Now**, **Later** or **Skip This Version**. You can also check yourself (Mac: **Recast → Check for Updates…**; Windows: **Check for updates** at the bottom of the window).
- **Mac and Windows:** a native Mac app (Apple Silicon + Intel, macOS 13+) and a native Windows app (Windows 10/11, 64-bit) with the same presets and settings

## Download & install

### Mac
1. **[Download Recast.zip](https://github.com/JunaidParamberi/recast/releases/latest/download/Recast.zip)** from the latest release.
2. Double-click the zip, then drag **Recast** into your **Applications** folder.
3. Open Recast. The first time, macOS will say it can't verify the developer, because Recast isn't notarized by Apple.
   Click **Done**, then go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.

### Windows
1. **[Download Recast-Windows.zip](https://github.com/JunaidParamberi/recast/releases/latest/download/Recast-Windows.zip)** from the latest release.
2. Right-click the zip → **Extract All…**, and move the **Recast** folder wherever you like. Keep the folder together, because `Recast.exe` needs the `ffmpeg` folder next to it.
3. Double-click **Recast.exe**. If Windows shows *"Windows protected your PC"*, click **More info → Run anyway**. You only need to do this once, because the app isn't code-signed.

There's nothing else to install on either system: no Homebrew, no .NET, no Terminal and no FFmpeg.

## How to use

1. Pick what to make in **Convert to** at the top, for example *HAP .mov + WAV* or *MP4 · H.264*.
2. Optional: set a **Name**, **Version** and **Date**, choose where to **Save**, and pick the **Quality**.
   The preview line shows exactly which files you'll get.
3. **Drop** your files or folders onto the big drop area, or click it to browse.
4. When it's done, click **Show in Finder**.

**Example output** for *HAP .mov + WAV*, with name `My Show`, version `v2` and the date turned on:

```
My Show v2 01-01-27 d3/
    My Show VIDEO v2 01-01-27.mov
    My Show AUDIO v2 01-01-27 for d3.wav
```

The full walkthrough is in the **[user guide](docs/USER_GUIDE.md)**.

## Output formats

| Preset | File | Video | Audio |
| --- | --- | --- | --- |
| HAP .mov + WAV | `.mov` + `.wav` | HAP / HAP Q / HAP Alpha | 16-bit PCM (inside) + separate 16-bit WAV |
| HAP .mov | `.mov` | HAP / HAP Q / HAP Alpha | 16-bit PCM |
| WAV for d3 | `.wav` | — | 16-bit PCM, plain header |
| MP4 · H.264 | `.mp4` | H.264, CRF 18 | AAC 256 kbps |
| MP4 · H.265 | `.mp4` | HEVC, CRF 22 (`hvc1`, plays in QuickTime) | AAC 256 kbps |
| MOV · H.264 | `.mov` | H.264, CRF 18 | AAC 256 kbps |
| MOV · ProRes 422 HQ | `.mov` | ProRes 422 HQ, 10-bit | 16-bit PCM |
| MOV · ProRes 4444 | `.mov` | ProRes 4444 with alpha | 16-bit PCM |
| AVI · MJPEG | `.avi` | Motion JPEG | 16-bit PCM |
| MKV · H.264 | `.mkv` | H.264 | AAC |
| WebM · VP9 | `.webm` | VP9 | Opus |
| WAV 16/24-bit, AIFF, MP3, AAC, FLAC | audio file | — | as named |

Notes: HAP pads the width and height to a multiple of 4, and H.264/H.265/MJPEG/VP9 pad to an even size, as those codecs require. General presets save into a `… converted` folder; media-server presets save into a `… d3` folder. Turn off **Folder per file** to save the files directly.

Accepted inputs include MOV, MP4, M4V, MXF, AVI, MKV, WebM, MPEG, WAV, AIFF, MP3, M4A, AAC and FLAC.

## Build from source

```bash
git clone https://github.com/JunaidParamberi/recast.git
cd recast
```

**Mac app.** Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```bash
./scripts/build.sh
```

This downloads the HAP-enabled FFmpeg builds into `vendor/`, compiles a universal binary, and creates `build/Recast.app` and `build/Recast.zip`.

**Windows app.** Requires the [.NET 8 SDK](https://dotnet.microsoft.com/download). It builds on Windows (Git Bash), macOS or Linux.

```bash
./scripts/build-windows.sh
```

This downloads the Windows FFmpeg build into `vendor/`, compiles one self-contained `Recast.exe`, and creates `build/Recast-Windows.zip`.

### Automatic releases

Every push to `main` runs [`.github/workflows/release.yml`](.github/workflows/release.yml). It reads the commit messages since the last release ([Conventional Commits](https://www.conventionalcommits.org)) and decides the version:

| Commit message starts with | Release |
| --- | --- |
| `fix:` or `perf:` | patch, e.g. 1.0.0 → 1.0.1 |
| `feat:` | minor, e.g. 1.0.1 → 1.1.0 |
| `feat!:` / `fix!:` or a `BREAKING CHANGE` note | major, e.g. 1.1.0 → 2.0.0 |
| `docs:`, `chore:`, `ci:`, `refactor:`, `style:`, `test:` | no release |

Every push and pull request is also compiled for Mac and Windows by [`.github/workflows/build.yml`](.github/workflows/build.yml), so mistakes show up before a release.

If there's something to release, GitHub builds the Mac app (on macOS) and the Windows app, then publishes **vX.Y.Z** with `Recast.zip`, `Recast-Windows.zip` and release notes made from the commit messages. The first release is **v1.0.0**.

Work on a `feat/…` or `fix/…` branch, then merge it into `main` with a commit or pull-request title such as `feat: add GIF preset` or `fix: keep audio in sync`. With squash merging, the PR title is used. You can also start a release by hand from **Actions → Release → Run workflow**.

### Project layout

```
Sources/main.swift          Mac app: converter engine, SwiftUI interface, AppKit app shell
Resources/                  Mac app bundle metadata and icon
windows/Core.cs             Windows engine: presets, naming, FFmpeg runner, settings
windows/MainWindow.xaml(.cs) Windows interface (WPF)
windows/Assets/             Windows icon and launch splash
scripts/build.sh            Builds the Mac app (Recast.app + Recast.zip, universal)
scripts/fetch-ffmpeg.sh     Downloads the Mac FFmpeg builds (with HAP) into vendor/
scripts/build-windows.sh    Builds the Windows app (Recast-Windows.zip)
docs/                       User guide and images
```

### How it works

Recast is a small native app on each platform: Swift with SwiftUI and AppKit on Mac, and C# with WPF on Windows, with no other dependencies. Both versions use the same presets and FFmpeg arguments. For each file, Recast runs the bundled `ffmpeg` with:

- **HAP:** `-c:v hap -format hap|hap_q|hap_alpha -compressor snappy`, padding to a multiple of 4, with audio as `pcm_s16le`
- **WAV for d3:** `-c:a pcm_s16le -ac 2 -ar 48000 -fflags +bitexact`, which gives a 16-bit file with a plain PCM header
- **Other presets:** standard encoders (`libx264`, `libx265`, `prores_ks`, `mjpeg`, `libvpx-vp9`, `libmp3lame`, `aac`, `flac`). Each preset is defined in one place per platform (`Preset.all` in `Sources/main.swift` and `Preset.Build()` in `windows/Core.cs`), so adding a format is a few lines.

Progress is read from FFmpeg's `-progress` output.

**Updates:** at launch, Recast asks the GitHub API for the latest release (`/repos/JunaidParamberi/recast/releases/latest`). If its version is newer and has the right download (`Recast.zip` or `Recast-Windows.zip`), Recast offers to update. Recast then downloads and unpacks it, quits, swaps in the new version and starts it again. If the app's folder can't be written to, the new version is left in Downloads (Mac) or opened in Explorer (Windows) for you to move yourself.

## Contributing

Issues and pull requests are welcome. Please keep the app simple: one window, sensible defaults, no setup for users.

## Credits & license

- **Recast** © 2026 [Junaid Paramberi](https://github.com/JunaidParamberi), released under the **[GNU GPL v3](LICENSE)**.
- **FFmpeg** is made by the [FFmpeg developers](https://ffmpeg.org) and licensed under the GPL. Recast bundles the static macOS builds by [Martin Riedl](https://ffmpeg.martin-riedl.de) and the Windows builds by [BtbN](https://github.com/BtbN/FFmpeg-Builds), both of which include the Snappy library for HAP encoding. The FFmpeg source code is available from [ffmpeg.org](https://ffmpeg.org/download.html).
- **HAP** is a video codec by [Vidvox](https://hap.video).
- "disguise" and "d3" are trademarks of disguise Technologies Ltd. Recast is an independent project and isn't affiliated with or endorsed by disguise.
