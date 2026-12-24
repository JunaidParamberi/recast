# Recast user guide

Recast converts video and audio to the format you need: **HAP** for media servers like disguise (d3), plus MP4, MOV, ProRes, AVI, WebM, MKV, WAV, MP3, AAC, FLAC and AIFF.

## 1. Install

1. Download **[Recast.zip](https://github.com/JunaidParamberi/recast/releases/latest/download/Recast.zip)**.
2. Double-click it and drag **Recast** into **Applications**.
3. The first time you open it, macOS shows a warning because the app isn't notarized by Apple:
   - Click **Done**.
   - Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**, then **Open**.

You only do this once. Recast includes its own video engine, so you don't need anything else.

## 2. The window

| Part | What it does |
| --- | --- |
| **Convert to** (top) | Pick the output. **Media servers:** HAP .mov + WAV, HAP .mov, or WAV for d3. **Video:** MP4, MOV, ProRes, AVI, MKV or WebM. **Audio:** WAV, AIFF, MP3, AAC or FLAC. Audio presets also pull the sound out of a video. |
| **Drop area** | Drop files or whole folders here, or click to browse. Folders are searched, including subfolders. |
| **Name** | Leave it empty to keep the original file name, or type a new name. With several files, they're numbered `01`, `02`… |
| **Version** | Optional tag such as `v3` or `R31`, added to every name. |
| **Date** | Adds today's date (`dd-mm-yy`) to every name. |
| **Save to** | **Next to the original file**, or **Choose a folder…** to pick any folder or drive. Recast remembers it. |
| **Folder per file** | Puts each file's results in its own folder. Turn it off to save the files loose. |
| **Quality** | For HAP presets: **HAP** (standard, smallest), **HAP Q** (best quality, larger) or **HAP Alpha** (keeps transparency). Audio at **48 kHz** or **44.1 kHz** for presets that use it. |
| **Preview** | Shows exactly which folder and file names you'll get. |

## 3. Converting

1. Drop files on the window, or on Recast's Dock icon.
2. Watch the progress ring, or keep working; the Dock icon shows the percentage.
3. When it's done, Recast plays a sound and shows the result. Click **Show in Finder** to see the files, or **Convert more**.

You can cancel at any time. Unfinished files are removed, and your originals are never touched.

## 4. Tips

- **"Bad file" WAV in your media server?** Use **WAV for d3 (16-bit)** on that WAV. Recast rewrites it as a plain 16-bit PCM file with the same sound.
- **Match your sample rate.** Set Recast to the same rate as your audio output, usually 48 kHz.
- **Already-compressed MP4s** don't get sharper when converted. HAP is about smooth playback, not quality gain.
- **Large LED canvases** make big HAP files. That's expected, because HAP trades file size for playback speed.

## 5. Troubleshooting

| Problem | Fix |
| --- | --- |
| "Recast can't be opened" or "developer cannot be verified" | Follow step 3 of *Install* (Open Anyway). |
| "Engine issue" in the top right | The app copy is incomplete. Download a fresh Recast.zip. |
| "Save folder not found" | The drive is disconnected or the folder was moved. Pick a folder again under **Save to**. |
| A file shows "has no video" or "has no audio" | That file doesn't contain that kind of track. Pick an audio or video preset instead. |

Found a bug? [Open an issue](https://github.com/JunaidParamberi/recast/issues).
