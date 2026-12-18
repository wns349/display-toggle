using System.Drawing.Drawing2D;

namespace DisplayToggle.UI;

/// <summary>A small on/off switch in the black-and-white style of the icon.</summary>
internal sealed class ToggleSwitch : Control
{
    private bool _checked;
    private bool _hover;

    /// <summary>Raised when the user flips the switch (not when <see cref="Checked"/> is set from code).</summary>
    public event Action<bool>? Toggled;

    public ToggleSwitch()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor | ControlStyles.Selectable, true);
        BackColor = Color.Transparent;
        Cursor = Cursors.Hand;
        TabStop = true;
        AccessibleRole = AccessibleRole.CheckButton;
        Size = new Size(40, 20);
    }

    public bool Checked
    {
        get => _checked;
        set { if (_checked != value) { _checked = value; AccessibleDescription = value ? "On" : "Off"; Invalidate(); } }
    }

    private void Flip()
    {
        if (!Enabled) return;
        Toggled?.Invoke(!_checked);
    }

    protected override void OnClick(EventArgs e) { base.OnClick(e); Focus(); Flip(); }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode is Keys.Space or Keys.Enter) { Flip(); e.Handled = true; }
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnEnabledChanged(EventArgs e) { Cursor = Enabled ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var t = Theme.Current;
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var h = Math.Min(Height - 6f, (Width - 6f) / 2f); // room for the focus ring
        var w = h * 2f;
        var r = new RectangleF((Width - w) / 2f, (Height - h) / 2f, w - 1, h - 1);
        var alpha = Enabled ? 255 : 90;
        var pad = h * 0.2f;
        var knob = h - pad * 2;
        if (_checked)
        {
            using var track = new SolidBrush(Color.FromArgb(alpha, t.SwitchOn));
            Icons.DrawRounded(g, null, track, r, r.Height / 2);
            using var k = new SolidBrush(Color.FromArgb(alpha, t.SwitchKnobOn));
            g.FillEllipse(k, r.Right - pad - knob, r.Top + pad, knob, knob);
        }
        else
        {
            using var pen = new Pen(Color.FromArgb(alpha, _hover && Enabled ? t.Text : t.SwitchOff), 1.2f);
            Icons.DrawRounded(g, pen, null, r, r.Height / 2);
            using var k = new SolidBrush(Color.FromArgb(alpha, _hover && Enabled ? t.Text : t.SwitchOff));
            var small = knob * 0.8f;
            g.FillEllipse(k, r.Left + pad + (knob - small) / 2, r.Top + pad + (knob - small) / 2, small, small);
        }
        if (Focused && ShowFocusCues)
        {
            var f = r; f.Inflate(2, 2);
            using var pen = new Pen(t.Focus, 1f) { DashStyle = DashStyle.Dot };
            Icons.DrawRounded(g, pen, null, f, f.Height / 2);
        }
    }
}
