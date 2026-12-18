using System.Drawing.Drawing2D;

namespace DisplayToggle.UI;

/// <summary>A grouped box of rows with thin separators, like a Windows 11 settings card.</summary>
internal sealed class Section : Control
{
    public Section()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
    }

    /// <summary>Stacks the visible children top to bottom at full width; the section's height follows.</summary>
    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        var y = 0;
        foreach (Control c in Controls)
        {
            if (!c.Visible) continue;
            var h = c is DisplaySettingsRow r ? r.PreferredRowHeight : c.Height;
            c.SetBounds(0, y, Width, h);
            y += h;
        }
        if (Height != y) Height = y;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var t = Theme.Current;
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var bg = new SolidBrush(t.Surface);
        using var border = new Pen(t.Border);
        Icons.DrawRounded(g, border, bg, new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), LogicalToDeviceUnits(6));
        var first = true;
        foreach (Control c in Controls)
        {
            if (!c.Visible) continue;
            if (!first) g.DrawLine(border, LogicalToDeviceUnits(12), c.Top, Width - LogicalToDeviceUnits(12), c.Top);
            first = false;
        }
    }
}

/// <summary>A simple settings row: a label on the left, a control (or text) on the right.</summary>
internal sealed class SimpleRow : Control
{
    private readonly Label _label = new() { AutoSize = false, TextAlign = ContentAlignment.MiddleLeft, BackColor = Color.Transparent, UseMnemonic = false };
    private readonly Control _right;

    public SimpleRow(string text, Control right)
    {
        SetStyle(ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
        _label.Text = text;
        _right = right;
        Controls.Add(_label);
        Controls.Add(right);
        Height = 40;
        ApplyTheme();
    }

    public void ApplyTheme()
    {
        _label.ForeColor = Theme.Current.Text;
        _label.Font = Theme.Body;
        if (_right is Label l && _right is not LinkLabel) { l.ForeColor = Theme.Current.SubtleText; l.Font = Theme.Body; }
    }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        int U(int v) => LogicalToDeviceUnits(v);
        var pad = U(12);
        var rw = _right is ToggleSwitch ? U(40) : TextRenderer.MeasureText(_right.Text, _right.Font).Width + U(6);
        var rh = _right is ToggleSwitch ? U(22) : U(20);
        _right.Bounds = new Rectangle(Width - pad - rw, (Height - rh) / 2, rw, rh);
        _label.Bounds = new Rectangle(pad, 0, Math.Max(0, _right.Left - pad * 2), Height);
    }
}
