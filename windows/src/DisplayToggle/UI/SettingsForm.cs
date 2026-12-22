using System.Diagnostics;
using System.Runtime.InteropServices;
using DisplayToggle.Core;

namespace DisplayToggle.UI;

/// <summary>Settings: Displays (name, shortcut, switch on one line), General, About.</summary>
internal sealed class SettingsForm : Form
{
    public const string RepoUrl = "https://github.com/wns349/display-toggle";

    private readonly App _app;
    private readonly Label _displaysHeader = Header("Displays");
    private readonly Section _displays = new();
    private readonly Label _error = new() { AutoSize = false, UseMnemonic = false, BackColor = Color.Transparent };
    private readonly Label _generalHeader = Header("General");
    private readonly Section _general = new();
    private readonly ToggleSwitch _login = new();
    private readonly Label _loginError = new() { AutoSize = false, UseMnemonic = false, BackColor = Color.Transparent };
    private readonly Label _footnote = new() { AutoSize = false, UseMnemonic = false, BackColor = Color.Transparent,
        Text = "Turned-off displays come back on after a restart, sign-out or replug, and when you quit Display Toggle." };
    private readonly Label _aboutHeader = Header("About");
    private readonly Section _about = new();
    private readonly LinkLabel _github = new() { Text = "GitHub", AutoSize = false, TextAlign = ContentAlignment.MiddleRight, BackColor = Color.Transparent };
    private readonly Label _version = new() { AutoSize = false, TextAlign = ContentAlignment.MiddleRight, BackColor = Color.Transparent };
    private readonly ToolTip _tip = new();

    public SettingsForm(App app)
    {
        _app = app;
        Text = "Display Toggle Settings";
        Icon = Icons.App;
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        MinimizeBox = true;
        StartPosition = FormStartPosition.Manual; // centered in OnLoad, once the size is known
        AutoScroll = true; // only when many remembered displays don't fit the screen
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96f, 96f);
        Font = Theme.Body;
        KeyPreview = true;

        _version.Text = "Version " + (typeof(SettingsForm).Assembly.GetName().Version?.ToString(3) ?? "0.1.0");
        _github.LinkClicked += (_, _) => Process.Start(new ProcessStartInfo(RepoUrl) { UseShellExecute = true });
        _tip.SetToolTip(_github, RepoUrl);

        _login.Checked = SafeLaunchAtLogin();
        _login.AccessibleName = "Launch at login";
        _login.Toggled += on =>
        {
            try { LaunchAtLogin.Set(on); _loginError.Text = ""; }
            catch (Exception e) { _loginError.Text = "Couldn't turn this on: " + e.Message; }
            _login.Checked = SafeLaunchAtLogin();
            PerformLayout();
        };
        _general.Controls.Add(new SimpleRow("Launch at login", _login));
        _about.Controls.Add(new SimpleRow("Display Toggle", _version));
        _about.Controls.Add(new SimpleRow("Source code", _github));

        Controls.AddRange(new Control[] { _displaysHeader, _displays, _error, _generalHeader, _general, _loginError, _footnote, _aboutHeader, _about });
        ApplyTheme();
        Rebuild();
        _app.Displays.Changed += OnChanged;
        _app.HotKeys.Changed += OnChanged;
    }

    private static bool SafeLaunchAtLogin() { try { return LaunchAtLogin.IsEnabled; } catch { return false; } }

    private static Label Header(string text) => new()
    {
        Text = text, AutoSize = false, UseMnemonic = false, BackColor = Color.Transparent, Font = Theme.SectionHeader,
    };

    private bool _pending;

    /// <summary>
    /// Rebuilds on the next turn of the message loop: changes often come from a click on one of the
    /// controls being replaced, and several can arrive at once.
    /// </summary>
    private void OnChanged()
    {
        if (IsDisposed || _pending || !IsHandleCreated) return;
        _pending = true;
        BeginInvoke(() => { _pending = false; if (!IsDisposed) Rebuild(); });
    }

    /// <summary>Updates rows in place (so a row being edited or recorded keeps its state), adding and removing as needed.</summary>
    private void Rebuild()
    {
        var wanted = _app.Displays.Displays.Select(d => (d.Key, (DisplayInfo?)d, d.ModelName))
            .Concat(_app.Displays.UnpluggedKeys().Select(k => (k, (DisplayInfo?)null, _app.Displays.KnownName(k))))
            .ToList();
        var rows = _displays.Controls.OfType<DisplaySettingsRow>().ToDictionary(r => r.Key);
        _displays.SuspendLayout();
        foreach (var (key, row) in rows)
        {
            if (wanted.All(w => w.Item1 != key) && !row.Busy) { _displays.Controls.Remove(row); row.Dispose(); }
        }
        for (var i = 0; i < wanted.Count; i++)
        {
            var (key, display, model) = wanted[i];
            if (!rows.TryGetValue(key, out var row) || row.IsDisposed)
            {
                row = new DisplaySettingsRow(_app, key);
                _displays.Controls.Add(row);
            }
            _displays.Controls.SetChildIndex(row, i);
            row.Update(display, model);
        }
        _displays.ResumeLayout(true);

        _error.Text = _app.Displays.LastError ?? "";
        _error.Visible = _error.Text.Length > 0;
        PerformLayout();
    }

    public void ApplyTheme()
    {
        var t = Theme.Current;
        BackColor = t.Background;
        ForeColor = t.Text;
        foreach (var h in new[] { _displaysHeader, _generalHeader, _aboutHeader }) h.ForeColor = t.Text;
        _error.ForeColor = t.Error;
        _error.Font = Theme.Small;
        _loginError.ForeColor = t.Error;
        _loginError.Font = Theme.Small;
        _footnote.ForeColor = t.SubtleText;
        _footnote.Font = Theme.Small;
        _version.ForeColor = t.SubtleText;
        _github.LinkColor = _github.ActiveLinkColor = _github.VisitedLinkColor = t.Text;
        _github.Font = Theme.Body;
        foreach (var r in _displays.Controls.OfType<DisplaySettingsRow>()) r.ApplyTheme();
        foreach (var s in new[] { _general, _about }) foreach (var r in s.Controls.OfType<SimpleRow>()) r.ApplyTheme();
        if (IsHandleCreated) UseDarkTitleBar(t.Dark);
        Invalidate(true);
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        UseDarkTitleBar(Theme.Current.Dark);
    }

    private void UseDarkTitleBar(bool dark)
    {
        var v = dark ? 1 : 0;
        _ = DwmSetWindowAttribute(Handle, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, ref v, sizeof(int));
    }

    private bool _placed;

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = area.Location; // on that screen first, so the size is right for its scaling
        PerformLayout();
        Location = new Point(area.Left + (area.Width - Width) / 2, area.Top + Math.Max(0, (area.Height - Height) / 2));
        _placed = true;
    }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        if (_displays is null) return; // during construction
        int U(int v) => LogicalToDeviceUnits(v);
        var pad = U(20);
        var width = U(520) - pad * 2;
        var top = AutoScrollPosition.Y; // 0, or negative when scrolled down
        var y = U(14);

        void Place(Control c, int height, int gapAfter)
        {
            if (!c.Visible) return;
            c.SetBounds(pad, top + y, width, height);
            y += height + gapAfter;
        }

        Place(_displaysHeader, U(22), U(6));
        _displays.Width = width;
        _displays.PerformLayout();
        Place(_displays, _displays.Height, U(6));
        Place(_error, U(18), U(4));
        y += U(10);
        Place(_generalHeader, U(22), U(6));
        _general.Width = width;
        _general.PerformLayout();
        Place(_general, _general.Height, U(6));
        _loginError.Visible = _loginError.Text.Length > 0;
        Place(_loginError, U(18), U(4));
        Place(_footnote, U(34), U(10));
        Place(_aboutHeader, U(22), U(6));
        _about.Width = width;
        _about.PerformLayout();
        Place(_about, _about.Height, 0);
        var content = y + U(20);
        // Not Screen.FromControl: before the window exists, that would create it too early.
        var area = Screen.FromPoint(IsHandleCreated ? new Point(Left + Width / 2, Top) : Cursor.Position).WorkingArea;
        var room = area.Height - (Height - ClientSize.Height) - U(20);
        var scrolls = content > room;
        var minSize = new Size(0, scrolls ? content : 0);
        if (AutoScrollMinSize != minSize) AutoScrollMinSize = minSize;
        var size = new Size(U(520) + (scrolls ? SystemInformation.VerticalScrollBarWidth : 0), scrolls ? room : content);
        if (ClientSize != size) ClientSize = size;
        if (_placed && Bottom > area.Bottom) Top = Math.Max(area.Top, area.Bottom - Height); // it grew past the edge
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        // Esc closes the window, unless a shortcut box or a name being edited wants it.
        if (keyData == Keys.Escape && !_displays.Controls.OfType<DisplaySettingsRow>().Any(r => r.Busy))
        {
            Close();
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnDeactivate(EventArgs e)
    {
        base.OnDeactivate(e);
        // Recording ends when focus leaves the window, so hotkeys are never left paused.
        foreach (var box in _displays.Controls.OfType<DisplaySettingsRow>().SelectMany(r => r.Controls.OfType<ShortcutBox>())) box.Cancel();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        _app.Displays.Changed -= OnChanged;
        _app.HotKeys.Changed -= OnChanged;
        _app.HotKeys.SetSuspended(false);
        base.OnFormClosed(e);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _tip.Dispose();
        base.Dispose(disposing);
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
}
