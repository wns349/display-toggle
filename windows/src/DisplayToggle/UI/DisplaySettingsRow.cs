using DisplayToggle.Core;

namespace DisplayToggle.UI;

/// <summary>
/// One display in Settings, on one line: name and state, its shortcut, and its switch.
/// Unplugged displays seen before stay listed, so their shortcut and nickname can be kept or forgotten.
/// </summary>
internal sealed class DisplaySettingsRow : Control
{
    private readonly App _app;
    private readonly NameEditor _name = new();
    private readonly Label _status = new() { AutoSize = false, AutoEllipsis = true, UseMnemonic = false, TextAlign = ContentAlignment.TopLeft };
    private readonly Label _forget = new() { AutoSize = false, Text = Theme.GlyphClear, TextAlign = ContentAlignment.MiddleCenter, Cursor = Cursors.Hand };
    private readonly ShortcutBox _shortcut = new();
    private readonly ToggleSwitch _switch = new();
    private readonly Label _note = new() { AutoSize = false, TextAlign = ContentAlignment.TopRight, UseMnemonic = false };
    private readonly ToolTip _tip = new();
    private static readonly Font ForgetFont = new(Theme.Glyphs.FontFamily, 7f);

    public string Key { get; }
    private DisplayInfo? _display;

    public DisplaySettingsRow(App app, string key)
    {
        _app = app;
        Key = key;
        SetStyle(ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
        foreach (var l in new[] { _status, _forget, _note }) l.BackColor = Color.Transparent;
        Controls.AddRange(new Control[] { _name, _status, _forget, _shortcut, _switch, _note });

        _name.CurrentNickname = () => _app.Displays.Nickname(Key);
        _name.Saved += text => _app.Displays.SetNickname(Key, text);
        _forget.Click += (_, _) => _app.Displays.Forget(Key);
        _tip.SetToolTip(_forget, "Forget this display, its nickname and its shortcut");
        _forget.AccessibleName = "Forget display";

        _shortcut.Validate = sc => ShortcutRules.Check(sc, Key, _app.HotKeys.All, _app.Displays.NameFor, _app.HotKeys.CanRegister);
        _shortcut.Changed += sc => _app.HotKeys.Set(Key, sc);
        _shortcut.RecordingChanged += rec => _app.HotKeys.SetSuspended(rec);
        _shortcut.MessageChanged += UpdateNote;
        _switch.Toggled += on => { if (_display is not null) _app.Displays.SetEnabled(_display.Key, on); };
        ApplyTheme();
    }

    public bool Busy => _shortcut.Recording || _name.Editing;

    public void ApplyTheme()
    {
        var t = Theme.Current;
        _status.ForeColor = t.SubtleText;
        _status.Font = Theme.Small;
        _forget.ForeColor = t.SubtleText;
        _forget.Font = ForgetFont;
        _note.ForeColor = t.Error;
        _note.Font = Theme.Small;
        _name.ApplyTheme();
        Invalidate(true);
    }

    /// <summary>Updates the row from the latest state. <paramref name="display"/> is null when not connected.</summary>
    public void Update(DisplayInfo? display, string modelName)
    {
        _display = display;
        var nickname = _app.Displays.Nickname(Key);
        var title = nickname ?? modelName;
        _name.Title = title;
        _status.Text = display is not null
            ? display.SettingsStatus
            : nickname is null ? "Not connected" : $"{modelName} · Not connected";
        _forget.Visible = display is null;
        _shortcut.Shortcut = _app.HotKeys.Get(Key);

        var locked = display is not null && display.IsActive && !_app.Displays.CanDisable(display);
        _switch.Checked = display?.IsActive ?? false;
        _switch.Enabled = display is not null && !locked;
        _switch.AccessibleName = title;
        _tip.SetToolTip(_switch, display is null ? $"{title} is not connected"
            : locked ? "Can't turn off your only display"
            : $"{(display.IsActive ? "Turn off" : "Turn on")} {title}");
        UpdateNote();
        PerformLayout();
    }

    private void UpdateNote()
    {
        var note = _shortcut.Message;
        if (note is null && !_shortcut.Recording && _app.HotKeys.Failed.Contains(Key))
            note = "Shortcut not active: already used by another app";
        var had = _note.Visible;
        _note.Text = note ?? "";
        _note.Visible = note is not null;
        if (had != _note.Visible) { Height = PreferredRowHeight; Parent?.PerformLayout(); }
    }

    public int PreferredRowHeight => LogicalToDeviceUnits(_note.Visible ? 62 : 46);

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        int U(int v) => LogicalToDeviceUnits(v);
        var pad = U(12);
        var top = U(6);
        var switchW = U(40);
        var boxW = U(120);
        var line = U(46) - top * 2;
        _switch.Bounds = new Rectangle(Width - pad - switchW, top + (line - U(22)) / 2, switchW, U(22));
        _shortcut.Bounds = new Rectangle(_switch.Left - U(10) - boxW, top + (line - U(26)) / 2, boxW, U(26));
        var textW = Math.Max(U(60), _shortcut.Left - U(10) - pad);
        _name.Bounds = new Rectangle(pad, top, textW, U(20));
        var forgetW = _forget.Visible ? U(16) : 0;
        var statusW = Math.Min(textW - forgetW, TextRenderer.MeasureText(_status.Text, _status.Font).Width + U(2));
        _status.Bounds = new Rectangle(pad, top + U(20), statusW, U(16));
        _forget.Bounds = new Rectangle(_status.Right, top + U(20), forgetW, U(16));
        _note.Bounds = new Rectangle(pad, U(44), Width - pad * 2, U(16));
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { _tip.Dispose(); _shortcut.Cancel(); }
        base.Dispose(disposing);
    }
}
