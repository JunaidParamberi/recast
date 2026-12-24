// Recast for Windows — main window
// Copyright (C) 2026 Junaid Paramberi — GPL-3.0 (see LICENSE)
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Media;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shell;
using IOPath = System.IO.Path;

namespace Recast;

public partial class MainWindow : Window
{
    static readonly string[] HapCodes = { "hap", "hap_q", "hap_alpha" };

    readonly AppSettings S = AppSettings.Load();
    readonly Converter converter = new();
    string? ffmpeg;
    string? lastFolder;
    bool busy;
    bool loading = true;
    bool rebuildingSave;

    public MainWindow()
    {
        InitializeComponent();

        BuildPresetBox();
        HapBox.ItemsSource = new[] { "HAP · standard", "HAP Q · best quality", "HAP Alpha · transparency" };
        HapBox.SelectedIndex = Math.Max(0, Array.IndexOf(HapCodes, S.HapFormat));
        RateBox.ItemsSource = new[] { "48 kHz", "44.1 kHz" };
        RateBox.SelectedIndex = S.SampleRate == 44100 ? 1 : 0;
        DateCheck.IsChecked = S.AddDate;
        SubfolderCheck.IsChecked = S.Subfolder;
        RebuildSaveBox();
        BuildFeatures();

        loading = false;
        ffmpeg = Engine.Find();
        UpdateEngine();
        UpdatePresetUI();
        UpdatePreview();
        SetRing(0);
    }

    // ---------- Startup ----------

    void Window_Loaded(object sender, RoutedEventArgs e)
    {
        if (!S.Welcomed)
        {
            WelcomePanel.Visibility = Visibility.Visible;
            WelcomePanel.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(500)));
        }
        else
        {
            FadeInMain();
        }
        _ = CheckUpdatesLaterAsync();
        if (App.StartupFiles.Length > 0)
        {
            if (WelcomePanel.Visibility == Visibility.Visible) CloseWelcome();
            Start(App.StartupFiles);
        }
    }

    void FadeInMain()
    {
        MainPanel.BeginAnimation(OpacityProperty,
            new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(450)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
    }

    void BuildFeatures()
    {
        var items = new (string glyph, string title, string text)[]
        {
            ("\uE896", "Drop files or whole folders", "MOV, MP4, WAV, MP3 and more."),
            ("\uE714", "Every common format", "HAP, ProRes, MP4, MOV, AVI, WebM, WAV, MP3, FLAC…"),
            ("\uE8B7", "Your names, your folders", "Add a version and date, save anywhere."),
            ("\uE72E", "Originals stay untouched", "Nothing to install — the engine is built in."),
        };
        foreach (var (glyph, title, text) in items)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 16) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var badge = new Border
            {
                Width = 40, Height = 40, CornerRadius = new CornerRadius(10),
                Background = (Brush)FindResource("AccentGradient"),
                Child = new TextBlock
                {
                    Text = glyph, FontFamily = (FontFamily)FindResource("Icons"), FontSize = 17,
                    Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            var texts = new StackPanel { Margin = new Thickness(14, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            texts.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, FontSize = 13.5 });
            texts.Children.Add(new TextBlock { Text = text, FontSize = 12, Foreground = (Brush)FindResource("SubBrush") });
            Grid.SetColumn(texts, 1);
            row.Children.Add(badge);
            row.Children.Add(texts);
            FeatureList.Children.Add(row);
        }
    }

    void Welcome_Click(object sender, RoutedEventArgs e) => CloseWelcome();

    void CloseWelcome()
    {
        S.Welcomed = true;
        S.Save();
        var fade = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(300));
        fade.Completed += (_, _) => WelcomePanel.Visibility = Visibility.Collapsed;
        WelcomePanel.BeginAnimation(OpacityProperty, fade);
        FadeInMain();
    }

    // ---------- Presets & settings ----------

    void BuildPresetBox()
    {
        PresetBox.Items.Clear();
        ComboBoxItem? selected = null;
        foreach (var g in Preset.Groups)
        {
            PresetBox.Items.Add(new ComboBoxItem
            {
                Content = g.ToUpperInvariant(), IsEnabled = false, FontSize = 10.5, FontWeight = FontWeights.Bold,
                Foreground = (Brush)FindResource("SubBrush"), Padding = new Thickness(8, 9, 8, 3)
            });
            foreach (var p in Preset.All.Where(p => p.Group == g))
            {
                var item = new ComboBoxItem { Content = p.Title, Tag = p.Id, Padding = new Thickness(18, 5, 8, 5) };
                PresetBox.Items.Add(item);
                if (p.Id == S.PresetId) selected = item;
            }
        }
        PresetBox.SelectedItem = selected ?? PresetBox.Items[1];
    }

    Preset CurrentPreset => Preset.Find((PresetBox.SelectedItem as ComboBoxItem)?.Tag as string);

    void Preset_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (loading) return;
        S.PresetId = CurrentPreset.Id;
        S.Save();
        UpdatePresetUI();
        UpdatePreview();
    }

    void UpdatePresetUI()
    {
        var p = CurrentPreset;
        PresetDetail.Text = p.Detail;
        IdleSub.Text = $"or click to choose files  ·  makes {p.Title}";
        HapBox.IsEnabled = p.UsesHap;
        RateBox.IsEnabled = p.UsesRate;
    }

    void Field_Changed(object sender, RoutedEventArgs e)
    {
        NameHint.Visibility = NameBox.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        VersionHint.Visibility = VersionBox.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        if (loading) return;
        S.AddDate = DateCheck.IsChecked == true;
        S.Subfolder = SubfolderCheck.IsChecked == true;
        S.HapFormat = HapCodes[Math.Clamp(HapBox.SelectedIndex, 0, 2)];
        S.SampleRate = RateBox.SelectedIndex == 1 ? 44100 : 48000;
        S.Save();
        UpdatePreview();
    }

    void RebuildSaveBox()
    {
        rebuildingSave = true;
        SaveBox.Items.Clear();
        SaveBox.Items.Add(new ComboBoxItem { Content = "Next to the original file", Tag = "orig" });
        if (!string.IsNullOrEmpty(S.SaveFolder))
            SaveBox.Items.Add(new ComboBoxItem { Content = "📁  " + S.SaveFolder, Tag = "folder", ToolTip = S.SaveFolder });
        SaveBox.Items.Add(new ComboBoxItem { Content = "Choose a folder…", Tag = "choose" });
        SaveBox.SelectedIndex = S.UseSaveFolder && !string.IsNullOrEmpty(S.SaveFolder) ? 1 : 0;
        rebuildingSave = false;
    }

    void Save_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (rebuildingSave || loading) return;
        var tag = (SaveBox.SelectedItem as ComboBoxItem)?.Tag as string;
        if (tag == "choose")
        {
            var dlg = new Microsoft.Win32.OpenFolderDialog { Title = "Choose where converted files are saved" };
            if (!string.IsNullOrEmpty(S.SaveFolder) && Directory.Exists(S.SaveFolder)) dlg.InitialDirectory = S.SaveFolder;
            if (dlg.ShowDialog(this) == true)
            {
                S.SaveFolder = dlg.FolderName;
                S.UseSaveFolder = true;
            }
        }
        else
        {
            S.UseSaveFolder = tag == "folder";
        }
        S.Save();
        Dispatcher.BeginInvoke(() => { RebuildSaveBox(); UpdatePreview(); });
    }

    ConvertSettings Snapshot() => new(
        S.SampleRate, S.HapFormat, S.AddDate, NameBox.Text, VersionBox.Text,
        S.UseSaveFolder && !string.IsNullOrEmpty(S.SaveFolder) ? S.SaveFolder : null, S.Subfolder);

    void UpdatePreview()
    {
        var s = Snapshot();
        var p = CurrentPreset;
        var custom = Naming.Clean(s.CustomName);
        var n = Naming.Names(custom.Length == 0 ? "‹original name›" : custom, 0, 1, s with { CustomName = "" });
        var place = s.OutputDir != null ? IOPath.GetFileName(s.OutputDir.TrimEnd('\\', '/')) : "‹next to original›";
        if (string.IsNullOrEmpty(place)) place = s.OutputDir ?? "";
        var lines = new List<string> { s.Subfolder ? $"{place} \\ {n.Base}{n.Suffix}{p.FolderTag} \\" : $"{place} \\" };
        foreach (var o in p.Outputs) lines.Add($"    {n.Base}{o.Label}{n.Suffix}{o.Trailer}.{o.Ext}");
        PreviewText.Text = string.Join("\n", lines);
    }

    void UpdateEngine()
    {
        bool ok = ffmpeg != null;
        EngineDot.Fill = ok ? new SolidColorBrush(Color.FromRgb(0x2E, 0xBD, 0x6B)) : new SolidColorBrush(Color.FromRgb(0xF0, 0x9A, 0x2B));
        EngineText.Text = ok ? "Engine ready" : "Engine missing";
    }

    void Engine_Click(object sender, RoutedEventArgs e)
    {
        ffmpeg = Engine.Find();
        UpdateEngine();
        if (ffmpeg != null) Msg("Engine ready", $"FFmpeg with HAP is built in:\n{ffmpeg}");
        else Msg("Engine missing", "ffmpeg.exe should be in the \"ffmpeg\" folder next to Recast.exe.\nPlease download Recast again and keep all files together.");
    }

    // ---------- Drag & drop / choose ----------

    void Window_DragOver(object sender, DragEventArgs e)
    {
        bool ok = !busy && e.Data.GetDataPresent(DataFormats.FileDrop);
        e.Effects = ok ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
        SetHover(ok);
    }

    void Window_DragLeave(object sender, DragEventArgs e) => SetHover(false);

    void Window_Drop(object sender, DragEventArgs e)
    {
        SetHover(false);
        if (busy || !e.Data.GetDataPresent(DataFormats.FileDrop)) return;
        if (e.Data.GetData(DataFormats.FileDrop) is not string[] paths) return;
        if (WelcomePanel.Visibility == Visibility.Visible) CloseWelcome();
        Start(paths);
    }

    void SetHover(bool on)
    {
        DropBorder.Stroke = on ? (Brush)FindResource("AccentBrush") : new SolidColorBrush(Color.FromRgb(0xC9, 0xC2, 0xE0));
        DropBg.Fill = new SolidColorBrush(on ? Color.FromArgb(0x26, 0x7A, 0x4D, 0xF2) : Color.FromArgb(0x0D, 0x7A, 0x4D, 0xF2));
        if (IdlePanel.Visibility == Visibility.Visible)
        {
            IdleTitle.Text = on ? "Release to convert" : "Drop videos, audio or folders";
            IdleGlyph.Text = on ? "\uE896" : "\uE710";
        }
    }

    void DropZone_Click(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (busy || IdlePanel.Visibility != Visibility.Visible) return;
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Title = "Choose files to convert",
            Multiselect = true,
            Filter = "Video and audio|*.mov;*.mp4;*.m4v;*.mxf;*.avi;*.mkv;*.webm;*.mpg;*.mpeg;*.wav;*.aif;*.aiff;*.mp3;*.m4a;*.aac;*.flac|All files|*.*"
        };
        if (dlg.ShowDialog(this) == true) Start(dlg.FileNames);
    }

    // ---------- Converting ----------

    async void Start(string[] paths)
    {
        if (busy) return;
        ffmpeg = Engine.Find();
        UpdateEngine();
        if (ffmpeg == null)
        {
            Msg("Engine missing", "ffmpeg.exe should be in the \"ffmpeg\" folder next to Recast.exe.\nPlease download Recast again and keep all files together.");
            return;
        }
        var files = Media.Collect(paths);
        if (files.Count == 0)
        {
            Msg("Nothing to convert", "No video or audio files were found in what you dropped.");
            return;
        }
        var s = Snapshot();
        if (s.OutputDir != null && !Directory.Exists(s.OutputDir))
        {
            Msg("Save folder not found", $"\"{s.OutputDir}\" isn't available. Is the drive connected?\nChoose another folder under Save to.");
            return;
        }

        var preset = CurrentPreset;
        var ff = ffmpeg;
        int count = files.Count;
        busy = true;
        SetState("work");
        SetRing(0);
        CancelButton.IsEnabled = true;
        WorkTitle.Text = count > 1 ? $"Converting 1 of {count}" : "Converting";
        WorkFile.Text = IOPath.GetFileName(files[0]);
        SettingsCard.IsEnabled = false;
        SettingsCard.Opacity = 0.6;
        PresetBox.IsEnabled = false;
        Taskbar.ProgressState = TaskbarItemProgressState.Normal;
        Taskbar.ProgressValue = 0;

        var result = await Task.Run(() => converter.Run(files, preset, ff, s,
            (idx, file, pct) => Dispatcher.BeginInvoke(() => OnProgress(idx, file, pct, count))));

        busy = false;
        SettingsCard.IsEnabled = true;
        SettingsCard.Opacity = 1;
        PresetBox.IsEnabled = true;
        Taskbar.ProgressState = TaskbarItemProgressState.None;
        Title = "Recast";
        ShowResult(result);
    }

    void OnProgress(int index, string? file, double pct, int count)
    {
        if (!busy) return;
        if (file != null)
        {
            WorkFile.Text = file;
            WorkTitle.Text = count > 1 ? $"Converting {index} of {count}" : "Converting";
        }
        var overall = Math.Clamp(((index - 1) + pct / 100.0) / count, 0, 1);
        SetRing(overall);
        Taskbar.ProgressValue = overall;
        Title = $"Recast — {(int)Math.Round(overall * 100)}%";
    }

    void ShowResult(ConvertResult r)
    {
        bool nothing = r.Made.Count == 0;
        bool clean = r.Problems.Count == 0;
        if (r.Folder != null) lastFolder = r.Folder;

        DoneCircle.Fill = new SolidColorBrush(nothing || !clean ? Color.FromRgb(0xF0, 0x9A, 0x2B) : Color.FromRgb(0x2E, 0xBD, 0x6B));
        DoneGlyph.Text = nothing ? "\uE7BA" : "\uE73E";
        DoneTitle.Text = nothing ? "Nothing was converted" : $"{r.Made.Count} file{(r.Made.Count == 1 ? "" : "s")} ready";
        var lines = r.Problems.Take(4).Select(p => "• " + p).ToList();
        if (r.Problems.Count > 4) lines.Add($"…and {r.Problems.Count - 4} more");
        DoneProblems.Text = string.Join("\n", lines);
        DoneProblems.Visibility = lines.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        ShowButton.Visibility = !nothing && lastFolder != null ? Visibility.Visible : Visibility.Collapsed;
        LastButton.Visibility = lastFolder != null ? Visibility.Visible : Visibility.Collapsed;
        SetState("done");
        (clean && !nothing ? SystemSounds.Asterisk : SystemSounds.Exclamation).Play();
        if (!IsActive) Taskbar.ProgressState = TaskbarItemProgressState.Paused; // subtle taskbar highlight
    }

    void SetState(string state)
    {
        IdlePanel.Visibility = state == "idle" ? Visibility.Visible : Visibility.Collapsed;
        WorkPanel.Visibility = state == "work" ? Visibility.Visible : Visibility.Collapsed;
        DonePanel.Visibility = state == "done" ? Visibility.Visible : Visibility.Collapsed;
        DropBorder.StrokeDashArray = state == "idle" ? new DoubleCollection { 4, 3 } : null;
        DropZone.Cursor = state == "idle" ? System.Windows.Input.Cursors.Hand : System.Windows.Input.Cursors.Arrow;
        var panel = state == "idle" ? IdlePanel : state == "work" ? (FrameworkElement)WorkPanel : DonePanel;
        panel.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(250)));
    }

    void SetRing(double p)
    {
        p = Math.Clamp(p, 0.0015, 0.9999);
        const double c = 52, r = 47;
        double a = p * 2 * Math.PI;
        var fig = new PathFigure { StartPoint = new Point(c, c - r), IsClosed = false };
        fig.Segments.Add(new ArcSegment(new Point(c + r * Math.Sin(a), c - r * Math.Cos(a)),
            new Size(r, r), 0, p > 0.5, SweepDirection.Clockwise, true));
        RingArc.Data = new PathGeometry(new[] { fig });
        RingText.Text = $"{(int)Math.Round(p * 100)}%";
    }

    void Cancel_Click(object sender, RoutedEventArgs e)
    {
        WorkTitle.Text = "Cancelling…";
        CancelButton.IsEnabled = false;
        converter.Cancel();
    }

    void Show_Click(object sender, RoutedEventArgs e)
    {
        if (lastFolder == null || !Directory.Exists(lastFolder)) return;
        try { Process.Start(new ProcessStartInfo("explorer.exe", $"\"{lastFolder}\"") { UseShellExecute = true }); }
        catch { }
    }

    void More_Click(object sender, RoutedEventArgs e)
    {
        Taskbar.ProgressState = TaskbarItemProgressState.None;
        SetState("idle");
    }

    // ---------- Updates ----------

    UpdateInfo? pendingUpdate;
    bool updating;

    async Task CheckUpdatesLaterAsync()
    {
        await Task.Delay(3000);
        await CheckUpdatesAsync(false);
    }

    async Task CheckUpdatesAsync(bool manual)
    {
        var info = await Updater.FetchLatestAsync();
        if (info == null || !Updater.IsNewer(info.Version, Updater.CurrentVersion))
        {
            if (manual) Msg("You're up to date", $"Recast {Updater.CurrentVersion} is the latest version.");
            return;
        }
        if (!manual && S.SkipVersion == info.Version) return;
        pendingUpdate = info;
        UpdateTitle.Text = $"Recast {info.Version} is available";
        UpdateSub.Text = $"You have {Updater.CurrentVersion}.  {info.FirstNote}";
        UpdateButtons.Visibility = Visibility.Visible;
        UpdateProgress.Visibility = Visibility.Collapsed;
        UpdateBanner.Visibility = Visibility.Visible;
        UpdateBanner.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(350)));
    }

    void CheckUpdates_Click(object sender, RoutedEventArgs e) => _ = CheckUpdatesAsync(true);

    void UpdateLater_Click(object sender, RoutedEventArgs e) => UpdateBanner.Visibility = Visibility.Collapsed;

    void UpdateSkip_Click(object sender, RoutedEventArgs e)
    {
        if (pendingUpdate != null) { S.SkipVersion = pendingUpdate.Version; S.Save(); }
        UpdateBanner.Visibility = Visibility.Collapsed;
    }

    async void UpdateNow_Click(object sender, RoutedEventArgs e)
    {
        if (pendingUpdate == null || updating) return;
        if (busy) { Msg("Still converting", "Update when the current conversion has finished."); return; }
        var info = pendingUpdate;
        updating = true;
        UpdateButtons.Visibility = Visibility.Collapsed;
        UpdateProgress.Visibility = Visibility.Visible;
        UpdateProgress.Value = 0;
        UpdateSub.Text = $"Downloading Recast {info.Version}…";
        try
        {
            var zip = IOPath.Combine(IOPath.GetTempPath(), $"Recast-{info.Version}.zip");
            await Updater.DownloadAsync(info.AssetUrl, zip, new Progress<double>(p => UpdateProgress.Value = p));
            UpdateSub.Text = "Installing… Recast will restart.";
            var cmd = await Task.Run(() => Updater.PrepareInstall(zip));
            Updater.LaunchInstaller(cmd);
            Application.Current.Shutdown();
        }
        catch (Exception ex)
        {
            updating = false;
            UpdateButtons.Visibility = Visibility.Visible;
            UpdateProgress.Visibility = Visibility.Collapsed;
            UpdateSub.Text = "The update didn't finish.";
            Msg("Update didn't finish", ex.Message + "\n\nThe download page will open so you can get the new version yourself.");
            try { Process.Start(new ProcessStartInfo(info.PageUrl) { UseShellExecute = true }); } catch { }
        }
    }

    void Msg(string title, string text) =>
        MessageBox.Show(this, text, title, MessageBoxButton.OK, MessageBoxImage.Information);

    protected override void OnClosing(CancelEventArgs e)
    {
        if (busy)
        {
            var answer = MessageBox.Show(this, "A conversion is still running. Stop it and quit?", "Recast",
                MessageBoxButton.YesNo, MessageBoxImage.Question);
            if (answer != MessageBoxResult.Yes) { e.Cancel = true; return; }
            converter.Cancel();
        }
        base.OnClosing(e);
    }
}
