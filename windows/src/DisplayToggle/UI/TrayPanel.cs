using System.Runtime.InteropServices;
using DisplayToggle.Core;

namespace DisplayToggle.UI;

/// <summary>
/// The panel that opens from the tray icon: one switch per display, then Turn All On, Settings… and Quit.
/// Closes when it loses focus.
/// </summary>
internal sealed class TrayPanel : Form
{
    private readonly App _app;
    private readonly ToolTip _tip = new();
    private readonly List<Control> _items = new();
    private bool _closing;

    public TrayPanel(App app)
    {
        _app = app;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96f, 96f);
        KeyPreview = true;
        Font = Theme.Body;
        BackColor = Theme.Current.Surface;
        Build();
        _app.Displays.Changed += OnChanged;
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= 0x80; // WS_EX_TOOLWINDOW: no taskbar button or Alt+Tab entry
            cp.ClassStyle |= 0x20000; // CS_DROPSHADOW
            return cp;
        }
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        var round = 2; // DWMWCP_ROUND: rounded corners on Windows 11 (ignored on Windows 10)
        _ = DwmSetWindowAttribute(Handle, 33, ref round, sizeof(int));
    }

    private bool _pending;

    /// <summary>
    /// Rebuilds on the next turn of the message loop: changes often come from a click on one of the
    /// controls being replaced, and several can arrive at once.
    /// </summary>
    private void OnChanged()
    {
        if (IsDisposed || _pending || !IsHandleCreated) return;
        _pending = true;
        BeginInvoke(() => { _pending = false; if (!IsDisposed) Build(); });
    }

    private void Build()
    {
        var t = Theme.Current;
        BackColor = t.Surface;
        SuspendLayout();
        foreach (var c in _items) { Controls.Remove(c); c.Dispose(); }
        _items.Clear();
        int U(int v) => LogicalToDeviceUnits(v);
        var width = U(300);
        var y = U(10);

        var header = new Label { Text = "Displays", Font = Theme.Header, ForeColor = t.Text, BackColor = Color.Transparent,
            AutoSize = false, Bounds = new Rectangle(U(14), y, width - U(28), U(24)) };
        Add(header);
        y += U(28);

        foreach (var d in _app.Displays.Displays)
        {
            Add(new PanelDisplayRow(_app, d, _tip) { Bounds = new Rectangle(0, y, width, U(44)) });
            y += U(44);
        }

        if (_app.Displays.LastError is { } err)
        {
            var size = TextRenderer.MeasureText(err, Theme.Small, new Size(width - U(28), 0), TextFormatFlags.WordBreak);
            Add(new Label { Text = err, Font = Theme.Small, ForeColor = t.SubtleText, BackColor = Color.Transparent, AutoSize = false,
                UseMnemonic = false, Bounds = new Rectangle(U(14), y + U(2), width - U(28), size.Height + U(2)) });
            y += size.Height + U(6);
        }

        Add(new Divider { Bounds = new Rectangle(U(14), y + U(5), width - U(28), 1) });
        y += U(11);

        var allOn = new PanelButton("Turn All On") { Enabled = _app.Displays.HasDisabled };
        allOn.Click += (_, _) => _app.Displays.EnableAll();
        var settings = new PanelButton("Settings…");
        settings.Click += (_, _) => { CloseQuietly(); _app.ShowSettings(); };
        var quit = new PanelButton("Quit Display Toggle");
        quit.Click += (_, _) => { CloseQuietly(); _app.Quit(); };
        foreach (var b in new[] { allOn, settings, quit })
        {
            b.Bounds = new Rectangle(U(6), y, width - U(12), U(30));
            Add(b);
            y += U(30);
        }
        y += U(6);
        ClientSize = new Size(width, y);
        ResumeLayout(true);
    }

    private void Add(Control c) { _items.Add(c); Controls.Add(c); }

    /// <summary>Opens above the tray, at the edge of the screen the taskbar is on.</summary>
    public void ShowNear(Point cursor)
    {
        var screen = Screen.FromPoint(cursor);
        var wa = screen.WorkingArea;
        var b = screen.Bounds;
        var margin = LogicalToDeviceUnits(12);
        int x = Math.Clamp(cursor.X - Width / 2, wa.Left + margin, wa.Right - Width - margin);
        int y;
        if (wa.Bottom < b.Bottom) y = wa.Bottom - Height - margin;           // taskbar at the bottom
        else if (wa.Top > b.Top) y = wa.Top + margin;                         // top
        else
        {
            y = Math.Clamp(cursor.Y - Height / 2, wa.Top + margin, wa.Bottom - Height - margin);
            x = wa.Left > b.Left ? wa.Left + margin : wa.Right - Width - margin; // left or right
        }
        Location = new Point(x, y);
        CreateControl(); // make the window before showing it, so it can take the foreground right away
        Show();
        // Showing can hand focus straight back to the taskbar, which closes (and disposes) the panel.
        if (IsDisposed) return;
        // The tray click lets this app take the foreground, so the panel gets focus and closes when it loses it.
        SetForegroundWindow(Handle);
        if (!IsDisposed) Activate();
    }

    private void CloseQuietly() { _closing = true; Close(); }

    protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); if (!_closing) CloseQuietly(); }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (keyData == Keys.Escape) { CloseQuietly(); return true; }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var pen = new Pen(Theme.Current.Border);
        e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        _app.Displays.Changed -= OnChanged;
        base.OnFormClosed(e);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _tip.Dispose();
        base.Dispose(disposing);
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    private sealed class Divider : Control
    {
        public Divider() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true); }
        protected override void OnPaint(PaintEventArgs e) => e.Graphics.Clear(Theme.Current.Border);
    }
}

/// <summary>A display in the tray panel: icon, name, resolution or "Off", and its switch.</summary>
internal sealed class PanelDisplayRow : Control
{
    private readonly DisplayInfo _d;
    private readonly ToggleSwitch _switch = new();

    public PanelDisplayRow(App app, DisplayInfo d, ToolTip tip)
    {
        _d = d;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
        var locked = d.IsActive && !app.Displays.CanDisable(d);
        _switch.Checked = d.IsActive;
        _switch.Enabled = !locked;
        _switch.AccessibleName = d.DisplayName;
        _switch.Toggled += on => app.Displays.SetEnabled(d.Key, on);
        tip.SetToolTip(_switch, locked ? "Can't turn off your only display" : $"{(d.IsActive ? "Turn off" : "Turn on")} {d.DisplayName}");
        Controls.Add(_switch);
    }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        var w = LogicalToDeviceUnits(40);
        var h = LogicalToDeviceUnits(22);
        _switch.Bounds = new Rectangle(Width - LogicalToDeviceUnits(14) - w, (Height - h) / 2, w, h);
    }

    private static readonly Font GlyphFont = new(Theme.Glyphs.FontFamily, 13f);

    protected override void OnPaint(PaintEventArgs e)
    {
        var t = Theme.Current;
        int U(int v) => LogicalToDeviceUnits(v);
        var g = e.Graphics;
        TextRenderer.DrawText(g, _d.IsBuiltin ? Theme.GlyphLaptop : Theme.GlyphMonitor, GlyphFont,
            new Rectangle(U(10), 0, U(28), Height), _d.IsActive ? t.Text : t.SubtleText,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        var textLeft = U(44);
        var textW = _switch.Left - U(8) - textLeft;
        var flags = TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
        TextRenderer.DrawText(g, _d.DisplayName, Theme.Body, new Rectangle(textLeft, U(5), textW, U(19)), t.Text, flags);
        TextRenderer.DrawText(g, _d.PanelSubtitle, Theme.Small, new Rectangle(textLeft, U(23), textW, U(16)), t.SubtleText,
            flags & ~TextFormatFlags.EndEllipsis | TextFormatFlags.PathEllipsis);
    }
}

/// <summary>Full-width, menu-item-like button with a hover highlight.</summary>
internal sealed class PanelButton : Control
{
    private bool _hover;

    public PanelButton(string text)
    {
        Text = text;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor | ControlStyles.Selectable, true);
        BackColor = Color.Transparent;
        TabStop = true;
        AccessibleRole = AccessibleRole.MenuItem;
        AccessibleName = text;
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode is Keys.Enter or Keys.Space && Enabled) OnClick(EventArgs.Empty);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var t = Theme.Current;
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        if ((_hover || Focused) && Enabled)
        {
            using var b = new SolidBrush(t.Hover);
            Icons.DrawRounded(g, null, b, new RectangleF(0, 0, Width - 1, Height - 1), LogicalToDeviceUnits(4));
        }
        TextRenderer.DrawText(g, Text, Theme.Body, new Rectangle(LogicalToDeviceUnits(8), 0, Width - LogicalToDeviceUnits(16), Height),
            Enabled ? t.Text : t.SubtleText, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
    }
}
