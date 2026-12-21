using DisplayToggle.Core;
using DisplayToggle.UI;

namespace DisplayToggle;

internal static class Program
{
    private const string MutexName = @"Local\DisplayToggle.SingleInstance";
    private const string ShowSettingsEvent = @"Local\DisplayToggle.ShowSettings";

    [STAThread]
    private static void Main()
    {
        // One copy per user session. Opening the app again (Start menu, Explorer) shows Settings.
        using var mutex = new Mutex(initiallyOwned: true, MutexName, out var first);
        if (!first)
        {
            try { using var ev = EventWaitHandle.OpenExisting(ShowSettingsEvent); ev.Set(); } catch { /* the first copy is starting */ }
            return;
        }
        using var showSettings = new EventWaitHandle(false, EventResetMode.AutoReset, ShowSettingsEvent);

        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        // A UI glitch must not end the app: the app is what turns displays back on when it quits.
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (_, e) => ErrorLog.Write(e.Exception);
        Theme.Load();
        var firstRun = !File.Exists(SettingsStore.DefaultPath()); // before App, which saves the file
        var app = new App();

        // Wait for "show Settings" requests from second launches on a pool thread, then hop to the UI thread.
        var ui = SynchronizationContext.Current!;
        var registration = ThreadPool.RegisterWaitForSingleObject(showSettings,
            (_, _) => ui.Post(_ => app.ShowSettings(), null), null, Timeout.Infinite, executeOnlyOnce: false);

        // First launch with nothing set up yet: open Settings so the user sees where the app went.
        if (firstRun)
        {
            app.Store.Save(); // so the next launch isn't the first
            app.ShowSettings();
        }

        Application.Run(app);
        registration.Unregister(null);
    }
}
