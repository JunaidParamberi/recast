// Recast for Windows — core engine: presets, naming, file collection, FFmpeg runner, settings.
// Copyright (C) 2026 Junaid Paramberi — GPL-3.0 (see LICENSE)
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using IOPath = System.IO.Path;

namespace Recast;

public enum OutKind { Video, Audio }

public sealed record ConvertSettings(int SampleRate, string HapFormat, bool AddDate, string CustomName,
                                     string Version, string? OutputDir, bool Subfolder);

public sealed record Output(OutKind Kind, string Ext, string Label, string Trailer, Func<ConvertSettings, string[]> Codec);

public sealed record Preset(string Id, string Group, string Title, string Detail, string FolderTag,
                            bool UsesHap, bool UsesRate, Output[] Outputs)
{
    public bool MakesVideo => Outputs.Any(o => o.Kind == OutKind.Video);
    public bool MakesAudio => Outputs.Any(o => o.Kind == OutKind.Audio);

    public static readonly string[] Groups = { "Media servers (d3)", "Video", "Audio" };
    public static readonly Preset[] All = Build();
    public static Preset Find(string? id) => All.FirstOrDefault(p => p.Id == id) ?? All[0];

    // These FFmpeg arguments match the macOS version exactly.
    static Preset[] Build()
    {
        const string even = "pad=ceil(iw/2)*2:ceil(ih/2)*2";
        const string hapPad = "pad=ceil(iw/4)*4:ceil(ih/4)*4:0:0:black@0";
        const string media = "Media servers (d3)";
        static string R(ConvertSettings s) => s.SampleRate.ToString(CultureInfo.InvariantCulture);
        static string[] J(params string[][] parts) => parts.SelectMany(x => x).ToArray();
        static string[] Pcm16(ConvertSettings s) => new[] { "-c:a", "pcm_s16le", "-ar", R(s), "-ac", "2" };
        static string[] Hap(ConvertSettings s) =>
            J(new[] { "-vf", hapPad, "-c:v", "hap", "-format", s.HapFormat, "-compressor", "snappy" }, Pcm16(s));
        string[] aac = { "-c:a", "aac", "-b:a", "256k" };
        string[] h264 = { "-vf", even, "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p" };
        string[] bitexact = { "-fflags", "+bitexact" };
        string[] faststart = { "-movflags", "+faststart" };

        return new[]
        {
            new Preset("hap_wav", media, "HAP .mov + WAV", "HAP video and a separate 16-bit WAV", " d3", true, true, new[] {
                new Output(OutKind.Video, "mov", " VIDEO", "", Hap),
                new Output(OutKind.Audio, "wav", " AUDIO", " for d3", s => J(Pcm16(s), bitexact)) }),
            new Preset("hap", media, "HAP .mov", "HAP video with audio inside", " d3", true, true, new[] {
                new Output(OutKind.Video, "mov", " VIDEO", "", Hap) }),
            new Preset("wav_d3", media, "WAV for d3 (16-bit)", "Fixes WAVs that show as \u201Cbad file\u201D", " d3", false, true, new[] {
                new Output(OutKind.Audio, "wav", " AUDIO", " for d3", s => J(Pcm16(s), bitexact)) }),

            new Preset("mp4_h264", "Video", "MP4 · H.264", "Plays everywhere", " converted", false, false, new[] {
                new Output(OutKind.Video, "mp4", "", "", _ => J(h264, aac, faststart)) }),
            new Preset("mp4_h265", "Video", "MP4 · H.265 (HEVC)", "Smaller files, same quality", " converted", false, false, new[] {
                new Output(OutKind.Video, "mp4", "", "", _ => J(new[] { "-vf", even, "-c:v", "libx265", "-preset", "medium",
                    "-crf", "22", "-pix_fmt", "yuv420p", "-tag:v", "hvc1" }, aac, faststart)) }),
            new Preset("mov_h264", "Video", "MOV · H.264", "QuickTime, plays everywhere", " converted", false, false, new[] {
                new Output(OutKind.Video, "mov", "", "", _ => J(h264, aac)) }),
            new Preset("mov_prores422", "Video", "MOV · ProRes 422 HQ", "For editing, large files", " converted", false, true, new[] {
                new Output(OutKind.Video, "mov", "", "", s => J(new[] { "-c:v", "prores_ks", "-profile:v", "3",
                    "-pix_fmt", "yuv422p10le", "-vendor", "apl0" }, Pcm16(s))) }),
            new Preset("mov_prores4444", "Video", "MOV · ProRes 4444 (alpha)", "Keeps transparency", " converted", false, true, new[] {
                new Output(OutKind.Video, "mov", "", "", s => J(new[] { "-c:v", "prores_ks", "-profile:v", "4",
                    "-pix_fmt", "yuva444p10le", "-vendor", "apl0" }, Pcm16(s))) }),
            new Preset("avi", "Video", "AVI · MJPEG", "For older players and systems", " converted", false, true, new[] {
                new Output(OutKind.Video, "avi", "", "", s => J(new[] { "-vf", even, "-c:v", "mjpeg", "-q:v", "2",
                    "-pix_fmt", "yuvj420p" }, Pcm16(s))) }),
            new Preset("mkv", "Video", "MKV · H.264", "Matroska container", " converted", false, false, new[] {
                new Output(OutKind.Video, "mkv", "", "", _ => J(h264, aac)) }),
            new Preset("webm", "Video", "WebM · VP9", "For websites", " converted", false, false, new[] {
                new Output(OutKind.Video, "webm", "", "", _ => new[] { "-vf", even, "-c:v", "libvpx-vp9", "-crf", "31",
                    "-b:v", "0", "-row-mt", "1", "-pix_fmt", "yuv420p", "-c:a", "libopus", "-b:a", "160k" }) }),

            new Preset("wav16", "Audio", "WAV · 16-bit", "Uncompressed, works everywhere", " converted", false, true, new[] {
                new Output(OutKind.Audio, "wav", "", "", s => J(Pcm16(s), bitexact)) }),
            new Preset("wav24", "Audio", "WAV · 24-bit", "Uncompressed, studio quality", " converted", false, true, new[] {
                new Output(OutKind.Audio, "wav", "", "", s => new[] { "-c:a", "pcm_s24le", "-ar", R(s), "-ac", "2" }) }),
            new Preset("aiff", "Audio", "AIFF · 16-bit", "Uncompressed, Apple format", " converted", false, true, new[] {
                new Output(OutKind.Audio, "aiff", "", "", s => new[] { "-c:a", "pcm_s16be", "-ar", R(s), "-ac", "2" }) }),
            new Preset("mp3", "Audio", "MP3 · 320 kbps", "Small, plays everywhere", " converted", false, true, new[] {
                new Output(OutKind.Audio, "mp3", "", "", s => new[] { "-c:a", "libmp3lame", "-b:a", "320k", "-ar", R(s) }) }),
            new Preset("m4a", "Audio", "AAC · M4A 256 kbps", "Small, great for Apple devices", " converted", false, true, new[] {
                new Output(OutKind.Audio, "m4a", "", "", s => J(aac, new[] { "-ar", R(s) })) }),
            new Preset("flac", "Audio", "FLAC · lossless", "Smaller than WAV, same quality", " converted", false, true, new[] {
                new Output(OutKind.Audio, "flac", "", "", s => new[] { "-c:a", "flac", "-ar", R(s) }) }),
        };
    }
}

public static class Naming
{
    public static string Clean(string s)
    {
        var bad = IOPath.GetInvalidFileNameChars();
        var sb = new StringBuilder();
        foreach (var ch in s) sb.Append(bad.Contains(ch) ? '-' : ch);
        return sb.ToString().Trim().TrimEnd('.');
    }

    /// Base = main name; Suffix = " v3 24-12-26" style tags (may be empty).
    public static (string Base, string Suffix) Names(string original, int index, int count, ConvertSettings s)
    {
        var custom = Clean(s.CustomName);
        string b = custom.Length == 0 ? original : (count > 1 ? $"{custom} {index + 1:00}" : custom);
        var tags = new List<string>();
        var v = Clean(s.Version);
        if (v.Length > 0) tags.Add(v);
        if (s.AddDate) tags.Add(DateTime.Now.ToString("dd-MM-yy", CultureInfo.InvariantCulture));
        return (b, tags.Count == 0 ? "" : " " + string.Join(" ", tags));
    }
}

public static class Media
{
    static readonly HashSet<string> Extensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".mov", ".mp4", ".m4v", ".mxf", ".avi", ".mkv", ".webm", ".mpg", ".mpeg",
        ".wav", ".aif", ".aiff", ".mp3", ".m4a", ".aac", ".flac"
    };

    static bool IsMedia(string path)
    {
        var name = IOPath.GetFileName(path);
        return !name.StartsWith('.') && Extensions.Contains(IOPath.GetExtension(path));
    }

    static bool IsOutputFolder(string dir)
    {
        var n = IOPath.GetFileName(dir.TrimEnd('\\', '/'));
        return n.EndsWith(" d3", StringComparison.Ordinal) || n.EndsWith(" converted", StringComparison.Ordinal);
    }

    public static List<string> Collect(IEnumerable<string> paths)
    {
        var outList = new List<string>();
        foreach (var p in paths)
        {
            if (Directory.Exists(p)) Walk(p, outList);
            else if (File.Exists(p) && IsMedia(p)) outList.Add(p);
        }
        return outList.OrderBy(x => x, StringComparer.OrdinalIgnoreCase).ToList();
    }

    static void Walk(string dir, List<string> outList)
    {
        try
        {
            foreach (var f in Directory.EnumerateFiles(dir))
            {
                if ((File.GetAttributes(f) & FileAttributes.Hidden) != 0) continue;
                if (IsMedia(f)) outList.Add(f);
            }
            foreach (var d in Directory.EnumerateDirectories(dir))
            {
                if ((File.GetAttributes(d) & FileAttributes.Hidden) != 0 || IsOutputFolder(d)) continue;
                Walk(d, outList);
            }
        }
        catch (UnauthorizedAccessException) { }
        catch (IOException) { }
    }
}

public static class Engine
{
    /// FFmpeg ships next to Recast.exe in the "ffmpeg" folder.
    public static string? Find()
    {
        var baseDir = AppContext.BaseDirectory;
        foreach (var c in new[] { IOPath.Combine(baseDir, "ffmpeg", "ffmpeg.exe"), IOPath.Combine(baseDir, "ffmpeg.exe") })
            if (File.Exists(c)) return c;
        return null;
    }
}

public sealed class ConvertResult
{
    public List<string> Made { get; } = new();
    public List<string> Problems { get; } = new();
    public string? Folder { get; set; }
}

public sealed class Converter
{
    readonly object gate = new();
    Process? current;
    volatile bool cancelled;

    public void Cancel()
    {
        cancelled = true;
        lock (gate)
        {
            try { current?.Kill(true); } catch { }
        }
    }

    /// report(fileIndex 1-based, fileName or null, percent of this file 0-100)
    public ConvertResult Run(List<string> files, Preset preset, string ff, ConvertSettings s, Action<int, string?, double> report)
    {
        cancelled = false;
        var res = new ConvertResult();
        for (int i = 0; i < files.Count; i++)
        {
            var src = files[i];
            var file = IOPath.GetFileName(src);
            if (cancelled) { res.Problems.Add($"Cancelled before {file}"); break; }
            var name = IOPath.GetFileNameWithoutExtension(src).Trim();
            int index = i + 1;
            report(index, file, 0);

            var probe = Capture(ff, new[] { "-hide_banner", "-i", src });
            var streams = probe.Split('\n').Where(l => l.Contains("Stream #")).ToList();
            bool hasVideo = streams.Any(l => l.Contains("Video:") && !l.Contains("attached pic"));
            bool hasAudio = streams.Any(l => l.Contains("Audio:"));
            double duration = ParseDuration(probe);

            if (preset.MakesVideo && !hasVideo) res.Problems.Add($"{file}: has no video");
            if (preset.MakesAudio && !hasAudio) res.Problems.Add($"{file}: has no audio");
            var todo = preset.Outputs.Where(o => (o.Kind == OutKind.Video && hasVideo) || (o.Kind == OutKind.Audio && hasAudio)).ToList();
            if (todo.Count == 0) continue;

            var n = Naming.Names(name, i, files.Count, s);
            var parent = s.OutputDir ?? IOPath.GetDirectoryName(src)!;
            var folder = s.Subfolder ? IOPath.Combine(parent, $"{n.Base}{n.Suffix}{preset.FolderTag}") : parent;
            try { Directory.CreateDirectory(folder); }
            catch (Exception ex) { res.Problems.Add($"{file}: can't make folder ({ex.Message})"); continue; }

            bool made = false;
            for (int step = 0; step < todo.Count; step++)
            {
                if (cancelled) break;
                var o = todo[step];
                var outPath = Unique(IOPath.Combine(folder, $"{n.Base}{o.Label}{n.Suffix}{o.Trailer}.{o.Ext}"));
                var args = new List<string> { "-nostdin", "-hide_banner", "-loglevel", "error", "-n", "-i", src };
                args.AddRange(o.Kind == OutKind.Video
                    ? new[] { "-map", "0:V:0", "-map", "0:a:0?" }
                    : new[] { "-map", "0:a:0", "-vn", "-map_metadata", "-1" });
                args.AddRange(o.Codec(s));
                args.AddRange(new[] { "-progress", "pipe:1", "-nostats", outPath });
                var err = Encode(ff, args, outPath, duration, step, todo.Count, pct => report(index, null, pct));
                if (err != null) res.Problems.Add($"{file} (.{o.Ext}): {err}");
                else { res.Made.Add(IOPath.GetFileName(outPath)); made = true; }
            }

            if (made) res.Folder = folder;
            else if (s.Subfolder)
            {
                try { if (Directory.Exists(folder) && !Directory.EnumerateFileSystemEntries(folder).Any()) Directory.Delete(folder); }
                catch { }
            }
        }
        return res;
    }

    static ProcessStartInfo Info(string ff, IEnumerable<string> args)
    {
        var psi = new ProcessStartInfo(ff)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in args) psi.ArgumentList.Add(a);
        return psi;
    }

    static string Capture(string ff, IEnumerable<string> args)
    {
        try
        {
            using var p = Process.Start(Info(ff, args))!;
            var errTask = p.StandardError.ReadToEndAsync();
            var outText = p.StandardOutput.ReadToEnd();
            p.WaitForExit();
            return outText + errTask.Result;
        }
        catch (Exception ex) { return ex.Message; }
    }

    string? Encode(string ff, List<string> args, string outPath, double duration, int step, int steps, Action<double> pct)
    {
        Process p;
        try { p = Process.Start(Info(ff, args))!; }
        catch (Exception ex) { return ex.Message; }
        lock (gate) current = p;
        var errTask = p.StandardError.ReadToEndAsync();
        string? line;
        int last = -1;
        while ((line = p.StandardOutput.ReadLine()) != null)
        {
            if (line.StartsWith("out_time_us=", StringComparison.Ordinal) && duration > 0 &&
                double.TryParse(line.AsSpan(12), NumberStyles.Float, CultureInfo.InvariantCulture, out var us))
            {
                var frac = Math.Clamp(us / 1_000_000 / duration, 0, 1);
                var v = (int)((step + frac) / steps * 100);
                if (v != last) { last = v; pct(v); }
            }
        }
        p.WaitForExit();
        lock (gate) current = null;
        var errText = errTask.Result.Trim();
        int code = p.ExitCode;
        p.Dispose();

        if (cancelled) { TryDelete(outPath); return "cancelled"; }
        if (code != 0)
        {
            TryDelete(outPath);
            var lastLine = errText.Split('\n').LastOrDefault()?.Trim();
            return string.IsNullOrEmpty(lastLine) ? $"FFmpeg stopped with error {code}" : lastLine;
        }
        return null;
    }

    static void TryDelete(string path) { try { if (File.Exists(path)) File.Delete(path); } catch { } }

    static string Unique(string path)
    {
        if (!File.Exists(path)) return path;
        var dir = IOPath.GetDirectoryName(path)!;
        var b = IOPath.GetFileNameWithoutExtension(path);
        var ext = IOPath.GetExtension(path);
        for (int n = 2; ; n++)
        {
            var c = IOPath.Combine(dir, $"{b} {n}{ext}");
            if (!File.Exists(c)) return c;
        }
    }

    static double ParseDuration(string s)
    {
        var m = Regex.Match(s, @"Duration: (\d+):(\d+):(\d+(?:\.\d+)?)");
        if (!m.Success) return 0;
        return double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) * 3600
             + double.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture) * 60
             + double.Parse(m.Groups[3].Value, CultureInfo.InvariantCulture);
    }
}

public sealed class AppSettings
{
    public string PresetId { get; set; } = "hap_wav";
    public int SampleRate { get; set; } = 48000;
    public string HapFormat { get; set; } = "hap";
    public bool AddDate { get; set; }
    public bool Subfolder { get; set; } = true;
    public bool UseSaveFolder { get; set; }
    public string? SaveFolder { get; set; }
    public bool Welcomed { get; set; }
    public string? SkipVersion { get; set; }

    static string FilePath => IOPath.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Recast", "settings.json");

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(FilePath))
                return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(FilePath)) ?? new AppSettings();
        }
        catch { }
        return new AppSettings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(IOPath.GetDirectoryName(FilePath)!);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch { }
    }
}
