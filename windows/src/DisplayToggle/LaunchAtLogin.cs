using System.Runtime.InteropServices;
using Microsoft.Win32;
using Windows.ApplicationModel;

namespace DisplayToggle;

/// <summary>
/// "Launch at login". The plain .exe uses the per-user Run key (no admin rights needed). The Store
/// (MSIX) version can't: its registry writes are kept inside the package, so it uses the package's
/// startup task instead, which also shows up in Task Manager's Startup tab.
/// </summary>
internal static class LaunchAtLogin
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    // Where Task Manager and Windows Settings keep "disabled" for Run entries: the first byte is odd.
    private const string ApprovedKey = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
    private const string ValueName = "DisplayToggle";
    private const string StartupTaskId = "DisplayToggleStartup"; // must match packaging/AppxManifest.xml

    private static string Command => $"\"{Environment.ProcessPath}\"";

    public static bool IsEnabled => PackageInfo.IsPackaged ? TaskState() is StartupTaskState.Enabled or StartupTaskState.EnabledByPolicy : RunKeyIsSet();

    /// <summary>Throws with a message the Settings window can show when Windows refuses.</summary>
    public static void Set(bool on)
    {
        if (!PackageInfo.IsPackaged) { SetRunKey(on); return; }
        var task = GetTask();
        if (!on) { task.Disable(); return; }
        var state = Run(() => task.RequestEnableAsync().AsTask());
        switch (state)
        {
            case StartupTaskState.Enabled or StartupTaskState.EnabledByPolicy: return;
            case StartupTaskState.DisabledByUser:
                throw new InvalidOperationException("it's turned off in Task Manager › Startup apps. Turn it on there.");
            case StartupTaskState.DisabledByPolicy:
                throw new InvalidOperationException("your organization's policy doesn't allow it.");
            default:
                throw new InvalidOperationException("Windows didn't allow it.");
        }
    }

    /// <summary>If it's on but the .exe moved, update the path. (The Store version never moves.)</summary>
    public static void RefreshPath()
    {
        if (PackageInfo.IsPackaged) return;
        using var key = Registry.CurrentUser.OpenSubKey(RunKey, writable: true);
        if (key?.GetValue(ValueName) is string s && s.Length > 0 && s != Command) key.SetValue(ValueName, Command);
    }

    private static bool RunKeyIsSet()
    {
        using var key = Registry.CurrentUser.OpenSubKey(RunKey);
        if (key?.GetValue(ValueName) is not string { Length: > 0 }) return false;
        using var approved = Registry.CurrentUser.OpenSubKey(ApprovedKey);
        return approved?.GetValue(ValueName) is not byte[] { Length: > 0 } state || (state[0] & 1) == 0;
    }

    private static void SetRunKey(bool on)
    {
        using var key = Registry.CurrentUser.CreateSubKey(RunKey);
        if (on) key.SetValue(ValueName, Command);
        else key.DeleteValue(ValueName, throwOnMissingValue: false);
        // Turning it on here also undoes "disabled" in Task Manager.
        using var approved = Registry.CurrentUser.OpenSubKey(ApprovedKey, writable: true);
        approved?.DeleteValue(ValueName, throwOnMissingValue: false);
    }

    private static StartupTask GetTask() => Run(() => StartupTask.GetAsync(StartupTaskId).AsTask());

    private static StartupTaskState TaskState() => GetTask().State;

    // WinRT calls finish on a pool thread; waiting from a pool thread keeps the UI thread's context out of it.
    private static T Run<T>(Func<Task<T>> f) => Task.Run(f).GetAwaiter().GetResult();
}

/// <summary>Whether this copy runs from an installed package (the Store version) or as a plain .exe.</summary>
internal static class PackageInfo
{
    public static readonly bool IsPackaged = Check();

    private static bool Check()
    {
        try
        {
            uint len = 0;
            // APPMODEL_ERROR_NO_PACKAGE (15700) means a plain .exe; ERROR_INSUFFICIENT_BUFFER (122) means packaged.
            return GetCurrentPackageFullName(ref len, IntPtr.Zero) != 15700;
        }
        catch (EntryPointNotFoundException) { return false; }
    }

    [DllImport("kernel32.dll")]
    private static extern int GetCurrentPackageFullName(ref uint length, IntPtr name);
}
