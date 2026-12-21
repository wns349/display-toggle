using DisplayToggle.Core;
using DisplayToggle.Platform;
using DisplayToggle.UI;
using Microsoft.Win32;
using System.Runtime.InteropServices;

namespace DisplayToggle;

/// <summary>The tray app: icon, panel, Settings, shortcuts, and making sure displays come back.</summary>
internal sealed class App : ApplicationContext
{
    public SettingsStore Store { get; }
    public DisplayManager Displays { get; }
    public HotKeys HotKeys { get; }

    private readonly NotifyIcon _tray;
    private readonly System.Windows.Forms.Timer _refreshTimer = new() { Interval = 300 };
    private readonly System.Windows.Forms.Timer _hotKeyTimer = new() { Interval = 30_000 };
    private readonly Control _invoker = new();
    private bool _trayGone;
    private TrayPanel? _panel;
    private SettingsForm? _settings;

    public App()
    {
        _invoker.CreateControl();
        Store = new SettingsStore(SettingsStore.DefaultPath());
        Store.Load();
        Displays = new DisplayManager(Store, new WindowsDisplayBackend());
        HotKeys = new HotKeys(Store, key => Displays.Toggle(key));

        // A display left off by a crash or force-quit of an earlier run comes back now.
        var left = Store.Settings.TurnedOff.ToList();
        if (!Displays.RestoreTurnedOff()) RetryRestore(left);
        HotKeys.RegisterAll();
        // Another app may hold one of our shortcuts at sign-in and let it go later.
        _hotKeyTimer.Tick += (_, _) =>
        {
            if (Store.RetryLoad()) { HotKeys.RegisterAll(); Displays.RestoreTurnedOff(); }
            else HotKeys.RetryFailed();
        };
        _hotKeyTimer.Start();
        try { LaunchAtLogin.RefreshPath(); } catch { /* not important */ }

        _tray = new NotifyIcon { Visible = true };
        _tray.MouseUp += (_, e) => { if (e.Button is MouseButtons.Left or MouseButtons.Right) TogglePanel(); };
        UpdateTrayIcon();
        Displays.Changed += () => RunOnUi(UpdateTrayIcon);

        // Windows reports display changes (replug, sign-in, Settings) here; wait for them to settle.
        _refreshTimer.Tick += (_, _) => { _refreshTimer.Stop(); Displays.Refresh(); };
        SystemEvents.DisplaySettingsChanged += OnSystemDisplayChange;
        SystemEvents.UserPreferenceChanged += OnPreferenceChanged;
        // Windows closes apps one by one at sign-out and shutdown. Ask to be last: if another app stops the
        // shutdown and the user cancels it, this one is still running and can turn displays back on.
        SetProcessShutdownParameters(0x100, 0);
        SystemEvents.SessionEnding += (_, _) => RestoreDisplays();
        Application.ApplicationExit += (_, _) => RestoreDisplays();
        AppDomain.CurrentDomain.ProcessExit += (_, _) => RestoreDisplays();
    }

    /// <summary>
    /// Windows couldn't list or change the displays at launch (say, the screen is locked): try again every
    /// 3 seconds for a minute, for the displays left off by the earlier run only.
    /// </summary>
    private void RetryRestore(IReadOnlyCollection<string> keys)
    {
        var tries = 20;
        var timer = new System.Windows.Forms.Timer { Interval = 3000 };
        timer.Tick += (_, _) =>
        {
            if (Displays.RestoreTurnedOff(keys) || --tries == 0) timer.Dispose();
        };
        timer.Start();
    }

    /// <summary>Forgets an unplugged display and lets go of its shortcut.</summary>
    public void Forget(string key)
    {
        Displays.Forget(key);
        HotKeys.RegisterAll();
    }

    private void RunOnUi(Action a)
    {
        if (_invoker.InvokeRequired) _invoker.BeginInvoke(a); else a();
    }

    private void OnSystemDisplayChange(object? sender, EventArgs e) => RunOnUi(() => { _refreshTimer.Stop(); _refreshTimer.Start(); });

    private void OnPreferenceChanged(object? sender, UserPreferenceChangedEventArgs e)
    {
        if (e.Category is not (UserPreferenceCategory.General or UserPreferenceCategory.Color or UserPreferenceCategory.VisualStyle)) return;
        RunOnUi(() =>
        {
            Theme.Load();
            UpdateTrayIcon();
            _settings?.ApplyTheme();
        });
    }

    private void UpdateTrayIcon()
    {
        if (_trayGone) return; // the last restores while exiting still report changes
        var on = !Displays.HasDisabled;
        _tray.Icon = Icons.Tray(on, SystemInformation.SmallIconSize.Width);
        _tray.Text = on ? "Display Toggle" : "Display Toggle (a display is off)";
    }

    private DateTime _panelClosedAt;

    private void TogglePanel()
    {
        if (_panel is { IsDisposed: false, Visible: true }) { _panel.Close(); return; }
        // Clicking the tray icon while the panel is open first closes it (it loses focus); don't reopen it.
        if (DateTime.UtcNow - _panelClosedAt < TimeSpan.FromMilliseconds(300)) return;
        Displays.Refresh();
        _panel = new TrayPanel(this);
        _panel.FormClosed += (_, _) =>
        {
            _panelClosedAt = DateTime.UtcNow;
            Displays.ClearError(); // it has been seen
            _panel = null; // a closed modeless form disposes itself
        };
        _panel.ShowNear(Cursor.Position);
        if (_panel is { IsDisposed: true }) _panel = null;
    }

    public void ShowSettings()
    {
        if (_settings is null || _settings.IsDisposed)
        {
            Displays.Refresh();
            _settings = new SettingsForm(this);
            _settings.FormClosed += (_, _) => { _settings = null; Displays.ClearError(); };
            _settings.Show();
        }
        if (_settings.WindowState == FormWindowState.Minimized) _settings.WindowState = FormWindowState.Normal;
        _settings.Activate();
        _settings.BringToFront();
    }

    /// <summary>
    /// Never leave a monitor dark with no app around to turn it back on. Safe to call again: a sign-out or
    /// shutdown that restored them can still be cancelled, and then the app keeps running.
    /// </summary>
    private void RestoreDisplays()
    {
        try
        {
            if (!Displays.RestoreTurnedOff()) ErrorLog.Write(new InvalidOperationException("A display is still off while exiting: " + Displays.LastError));
        }
        catch { /* best effort while exiting */ }
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetProcessShutdownParameters(uint level, uint flags);

    public void Quit()
    {
        RestoreDisplays();
        ExitThread();
    }

    protected override void ExitThreadCore()
    {
        RestoreDisplays();
        SystemEvents.DisplaySettingsChanged -= OnSystemDisplayChange;
        SystemEvents.UserPreferenceChanged -= OnPreferenceChanged;
        _refreshTimer.Dispose();
        _hotKeyTimer.Dispose();
        _trayGone = true;
        _tray.Visible = false;
        _tray.Dispose();
        HotKeys.Dispose();
        _settings?.Close();
        _panel?.Close();
        base.ExitThreadCore();
    }
}
