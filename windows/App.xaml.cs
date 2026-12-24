// Recast for Windows — Copyright (C) 2026 Junaid Paramberi — GPL-3.0
using System.Windows;

namespace Recast;

public partial class App : Application
{
    /// Files passed on the command line (e.g. files dropped onto Recast.exe or "Open with").
    public static string[] StartupFiles { get; private set; } = Array.Empty<string>();

    protected override void OnStartup(StartupEventArgs e)
    {
        StartupFiles = e.Args;
        base.OnStartup(e);
    }
}
