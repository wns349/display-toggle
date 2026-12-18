using DisplayToggle.Core;

namespace DisplayToggle.UI;

/// <summary>
/// A display's title: the nickname, else the model name. Double-click it, or click the pencil that
/// shows on hover, to rename inline. Enter saves, Esc cancels, clicking elsewhere saves; empty removes the nickname.
/// </summary>
internal sealed class NameEditor : Control
{
    private readonly Label _label = new() { AutoSize = false, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft, UseMnemonic = false };
    private readonly Label _pencil = new() { AutoSize = false, Text = Theme.GlyphEdit, TextAlign = ContentAlignment.MiddleCenter, Cursor = Cursors.Hand, Visible = false };
    private readonly TextBox _box = new() { Visible = false, BorderStyle = BorderStyle.FixedSingle };
    private readonly ToolTip _tip = new();
    private static readonly Font PencilFont = new(Theme.Glyphs.FontFamily, 8f);
    private bool _editing;
    private bool _cancelled;

    /// <summary>Current nickname to start editing from.</summary>
    public Func<string?>? CurrentNickname { get; set; }
    /// <summary>Called with the typed text when editing ends with a save.</summary>
    public event Action<string>? Saved;

    public NameEditor()
    {
        SetStyle(ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
        _label.BackColor = Color.Transparent;
        _pencil.BackColor = Color.Transparent;
        Controls.AddRange(new Control[] { _label, _pencil, _box });
        _label.DoubleClick += (_, _) => Begin();
        _pencil.Click += (_, _) => Begin();
        _tip.SetToolTip(_label, "Double-click to rename");
        _tip.SetToolTip(_pencil, "Rename");
        _pencil.AccessibleName = "Rename";
        _box.KeyDown += OnBoxKeyDown;
        _box.LostFocus += (_, _) => Finish(save: !_cancelled);
        _box.TextChanged += (_, _) =>
        {
            // Stop at the limit while typing (an emoji counts as one character).
            if (Nicknames.Length(_box.Text) > Nicknames.MaxLength)
            {
                var caret = _box.SelectionStart;
                _box.Text = Nicknames.Truncate(_box.Text);
                _box.SelectionStart = Math.Min(caret, _box.Text.Length);
            }
        };
        foreach (var c in new Control[] { this, _label, _pencil })
        {
            c.MouseEnter += (_, _) => ShowPencil(true);
            c.MouseLeave += (_, _) => ShowPencil(ClientRectangle.Contains(PointToClient(Cursor.Position)));
        }
        ApplyTheme();
    }

    public string Title
    {
        get => _label.Text;
        set { _label.Text = value; AccessibleName = value; _pencil.AccessibleName = "Rename " + value; PerformLayout(); }
    }

    public bool Editing => _editing;

    public void ApplyTheme()
    {
        var t = Theme.Current;
        _label.ForeColor = t.Text;
        _label.Font = Theme.Body;
        _pencil.ForeColor = t.SubtleText;
        _pencil.Font = PencilFont;
        _box.Font = Theme.Body;
        _box.BackColor = t.Surface;
        _box.ForeColor = t.Text;
    }

    private void ShowPencil(bool show) => _pencil.Visible = show && !_editing;

    public void Begin()
    {
        if (_editing) return;
        _editing = true;
        _cancelled = false;
        _box.Text = CurrentNickname?.Invoke() ?? "";
        _label.Visible = false;
        _pencil.Visible = false;
        _box.Visible = true;
        PerformLayout();
        _box.Focus();
        _box.SelectAll();
    }

    private void OnBoxKeyDown(object? sender, KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; Finish(save: true); }
        else if (e.KeyCode == Keys.Escape) { e.SuppressKeyPress = true; _cancelled = true; Finish(save: false); }
    }

    private void Finish(bool save)
    {
        if (!_editing) return;
        _editing = false;
        var text = _box.Text;
        _box.Visible = false;
        _label.Visible = true;
        if (save) Saved?.Invoke(text);
    }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        var pencilW = LogicalToDeviceUnits(20);
        var textW = TextRenderer.MeasureText(_label.Text, _label.Font).Width + LogicalToDeviceUnits(4);
        _label.Bounds = new Rectangle(0, 0, Math.Min(textW, Width - pencilW), Height);
        _pencil.Bounds = new Rectangle(_label.Right, 0, pencilW, Height);
        var boxH = _box.PreferredHeight;
        _box.Bounds = new Rectangle(0, (Height - boxH) / 2, Math.Min(Width, LogicalToDeviceUnits(200)), boxH);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _tip.Dispose();
        base.Dispose(disposing);
    }
}
