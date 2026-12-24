// Recast for Windows — in-app updates from GitHub Releases
// Copyright (C) 2026 Junaid Paramberi — GPL-3.0 (see LICENSE)
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Text.Json;
using IOPath = System.IO.Path;

namespace Recast;

public sealed record UpdateInfo(string Version, string Notes, string AssetUrl, string PageUrl)
{
    public string FirstNote =>
        Notes.Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l.StartsWith("- "))?.Substring(2) ?? "";
}

public static class Updater
{
    const string Repo = "JunaidParamberi/recast";
    const string AssetName = "Recast-Windows.zip";
    static readonly HttpClient Http = CreateClient();

    static HttpClient CreateClient()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromMinutes(15) };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("Recast-Updater");
        return c;
    }

    public static string CurrentVersion
    {
        get
        {
            var v = typeof(Updater).Assembly.GetName().Version;
            return v == null ? "0.0.0" : $"{v.Major}.{v.Minor}.{Math.Max(0, v.Build)}";
        }
    }

    public static bool IsNewer(string a, string b)
    {
        static int[] Parts(string s) => s.Trim().TrimStart('v', 'V').Split('.')
            .Select(p => int.TryParse(new string(p.TakeWhile(char.IsDigit).ToArray()), out var n) ? n : 0).ToArray();
        var x = Parts(a);
        var y = Parts(b);
        for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            int p = i < x.Length ? x[i] : 0, q = i < y.Length ? y[i] : 0;
            if (p != q) return p > q;
        }
        return false;
    }

    public static async Task<UpdateInfo?> FetchLatestAsync()
    {
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, $"https://api.github.com/repos/{Repo}/releases/latest");
            req.Headers.Accept.ParseAdd("application/vnd.github+json");
            using var resp = await Http.SendAsync(req);
            if (!resp.IsSuccessStatusCode) return null;
            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
            return Parse(doc.RootElement);
        }
        catch { return null; }
    }

    public static UpdateInfo? Parse(JsonElement root)
    {
        var tag = root.TryGetProperty("tag_name", out var t) ? t.GetString() ?? "" : "";
        if (tag.Length == 0) return null;
        string? asset = null;
        if (root.TryGetProperty("assets", out var assets) && assets.ValueKind == JsonValueKind.Array)
            foreach (var a in assets.EnumerateArray())
                if (a.TryGetProperty("name", out var n) && n.GetString() == AssetName &&
                    a.TryGetProperty("browser_download_url", out var u))
                    asset = u.GetString();
        if (asset == null) return null;
        var notes = root.TryGetProperty("body", out var b) && b.ValueKind == JsonValueKind.String ? b.GetString() ?? "" : "";
        var page = root.TryGetProperty("html_url", out var h) && h.ValueKind == JsonValueKind.String
            ? h.GetString() ?? "" : $"https://github.com/{Repo}/releases";
        return new UpdateInfo(tag.TrimStart('v', 'V'), notes, asset, page);
    }

    public static async Task DownloadAsync(string url, string dest, IProgress<double> progress)
    {
        using var resp = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
        resp.EnsureSuccessStatusCode();
        long total = resp.Content.Headers.ContentLength ?? 0;
        await using var src = await resp.Content.ReadAsStreamAsync();
        await using var fs = File.Create(dest);
        var buffer = new byte[81920];
        long done = 0;
        int n;
        while ((n = await src.ReadAsync(buffer)) > 0)
        {
            await fs.WriteAsync(buffer.AsMemory(0, n));
            done += n;
            if (total > 0) progress.Report((double)done / total);
        }
    }

    /// Unpacks the update and writes a small script that waits for Recast to close,
    /// copies the new files over this install and starts Recast again.
    /// If the install folder can't be written, the new version's folder is opened instead.
    public static string PrepareInstall(string zipPath)
    {
        var work = IOPath.Combine(IOPath.GetTempPath(), "RecastUpdate-" + Guid.NewGuid().ToString("N"));
        ZipFile.ExtractToDirectory(zipPath, work);
        var newDir = IOPath.Combine(work, "Recast");
        if (!File.Exists(IOPath.Combine(newDir, "Recast.exe")))
            throw new InvalidOperationException("The downloaded update doesn't contain Recast.exe.");
        var installDir = AppContext.BaseDirectory.TrimEnd('\\', '/');
        int pid = Environment.ProcessId;
        var cmd = IOPath.Combine(work, "update.cmd");
        File.WriteAllText(cmd, string.Join("\r\n", new[]
        {
            "@echo off",
            ":wait",
            $"tasklist /FI \"PID eq {pid}\" 2>nul | find \" {pid} \" >nul",
            "if not errorlevel 1 (",
            "  timeout /t 1 /nobreak >nul",
            "  goto wait",
            ")",
            $"robocopy \"{newDir}\" \"{installDir}\" /E /R:5 /W:1 /NFL /NDL /NJH /NJS >nul",
            "if errorlevel 8 (",
            $"  start \"\" explorer \"{newDir}\"",
            "  exit /b 1",
            ")",
            $"start \"\" \"{installDir}\\Recast.exe\"",
            ""
        }));
        return cmd;
    }

    public static void LaunchInstaller(string cmd)
    {
        var psi = new ProcessStartInfo("cmd.exe")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
        psi.ArgumentList.Add("/c");
        psi.ArgumentList.Add(cmd);
        Process.Start(psi);
    }
}
