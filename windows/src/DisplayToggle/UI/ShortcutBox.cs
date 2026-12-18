using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using DisplayToggle.Core;

namespace DisplayToggle.UI;

/// <summary>
/// Click, then press a key combination. The modifiers you hold show as you press them; the combo is
/// saved on the last key. Esc or a click elsewhere cancels; Delete or Backspace clears. A combo that is
/// taken is not saved: <see cref="Message"/> says why and the box keeps listening.
/// When a shortcut is set, the ⓧ at the right edge clears it.
/// </summary>
internal sealed class ShortcutBox : Control
{
    private Shortcut? _shortcut;
    private bool _recording;
    private Mods _held;
    private bool _hoverClear;
    private readonly ToolTip _tip = new() { InitialDelay = 400 };
    private string _lastTip = "";
    private static readonly Font ClearFont = new(Theme.Glyphs.FontFamily, 7f);

    /// <summary>Checks a combo; returns why it can't be used, or null to save it.</summary>
    public Func<Shortcut, ShortcutProblem?>? Validate { get; set; }

    /// <summary>Raised with the new shortcut, or null when cleared.</summary>
    public event Action<Shortcut?>? Changed;
    /// <summary>Raised when recording starts (true) or stops (false).</summary>
    public event Action<bool>? RecordingChanged;
    /// <summary>Raised when <see cref="Message"/> changes.</summary>
    public event Action? MessageChanged;

    public string? Message { get; private set; }

    public ShortcutBox()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor | ControlStyles.Selectable, true);
        BackColor = Color.Transparent;
        TabStop = true;
        Cursor = Cursors.Hand;
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = "Shortcut";
        Size = new Size(120, 26);
    }

    public Shortcut? Shortcut
    {
        get => _shortcut;
        set { _shortcut = value; AccessibleDescription = value?.Text ?? "None"; Invalidate(); }
    }

    public bool Recording => _recording;

    private int ClearWidth => LogicalToDeviceUnits(22);
    private Rectangle ClearRect => new(Width - ClearWidth, 0, ClearWidth, Height);
    private bool ShowsClear => _shortcut is not null && !_recording;

    private void SetMessage(string? m)
    {
        if (Message == m) return;
        Message = m;
        MessageChanged?.Invoke();
    }

    public void StartRecording()
    {
        if (_recording) return;
        _recording = true;
        _held = CurrentMods();
        SetMessage(null);
        Focus();
        Invalidate();
        RecordingChanged?.Invoke(true);
    }

    public void Cancel()
    {
        if (!_recording) return;
        _recording = false;
        _held = Mods.None;
        Invalidate();
        RecordingChanged?.Invoke(false);
    }

    public void Clear()
    {
        SetMessage(null);
        Cancel();
        Changed?.Invoke(null);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button != MouseButtons.Left) return;
        if (ShowsClear && ClearRect.Contains(e.Location)) { Clear(); return; }
        if (_recording) Cancel(); else StartRecording();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var overClear = ShowsClear && ClearRect.Contains(e.Location);
        if (overClear != _hoverClear) { _hoverClear = overClear; Invalidate(); }
        var tip = overClear ? "Clear shortcut"
            : _shortcut is null ? "Click, then press a key combination"
            : "Click, then press a new combination. Delete clears it; Esc cancels.";
        if (tip != _lastTip) { _lastTip = tip; _tip.SetToolTip(this, tip); }
    }

    protected override void OnMouseLeave(EventArgs e) { _hoverClear = false; Invalidate(); base.OnMouseLeave(e); }

    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Cancel(); }

    protected override bool IsInputKey(Keys keyData) => _recording || base.IsInputKey(keyData);

    /// <summary>Sees every key while recording, including Tab, arrows, Alt and F10 combos.</summary>
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (!_recording) return base.ProcessCmdKey(ref msg, keyData);
        const int WM_KEYDOWN = 0x100, WM_SYSKEYDOWN = 0x104;
        if (msg.Msg is WM_KEYDOWN or WM_SYSKEYDOWN) { HandleKey(keyData & Keys.KeyCode, (msg.LParam.ToInt64() & 0x40000000) != 0); return true; }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (!_recording)
        {
            if (e.KeyCode is Keys.Space or Keys.Enter) { StartRecording(); e.Handled = true; }
            else if (e.KeyCode is Keys.Delete or Keys.Back && _shortcut is not null) { Clear(); e.Handled = true; }
            base.OnKeyDown(e);
            return;
        }
        e.Handled = true;
        e.SuppressKeyPress = true;
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        base.OnKeyUp(e);
        if (_recording) { _held = CurrentMods(); Invalidate(); }
    }

    private void HandleKey(Keys key, bool isRepeat)
    {
        if (key is Keys.ShiftKey or Keys.ControlKey or Keys.Menu or Keys.LWin or Keys.RWin
            or Keys.LShiftKey or Keys.RShiftKey or Keys.LControlKey or Keys.RControlKey or Keys.LMenu or Keys.RMenu)
        {
            _held = CurrentMods();
            Invalidate();
            return;
        }
        if (isRepeat) return;
        var mods = CurrentMods();
        if (mods == Mods.None)
        {
            if (key == Keys.Escape) { SetMessage(null); Cancel(); return; }
            if (key is Keys.Delete or Keys.Back) { Clear(); return; }
        }
        var vk = (uint)key;
        var sc = new Shortcut(vk, mods, KeyLabel(vk));
        if (Validate?.Invoke(sc) is { } problem)
        {
            SetMessage($"{sc.Text}: {problem.Message}"); // keep recording, so another combo can be tried
            return;
        }
        SetMessage(null);
        Cancel();
        Changed?.Invoke(sc);
    }

    public static Mods CurrentMods()
    {
        var m = Mods.None;
        var k = ModifierKeys;
        if (k.HasFlag(Keys.Control)) m |= Mods.Ctrl;
        if (k.HasFlag(Keys.Alt)) m |= Mods.Alt;
        if (k.HasFlag(Keys.Shift)) m |= Mods.Shift;
        if ((GetKeyState(0x5B) & 0x8000) != 0 || (GetKeyState(0x5C) & 0x8000) != 0) m |= Mods.Win;
        return m;
    }

    /// <summary>The key's name on the current keyboard layout, e.g. "D", "F8", ";".</summary>
    public static string KeyLabel(uint vk)
    {
        if (Vk.FixedLabel(vk) is { } fixedLabel) return fixedLabel;
        var ch = MapVirtualKey(vk, 2 /* MAPVK_VK_TO_CHAR */) & 0x7FFFFFFF;
        if (ch > 32) return char.ToUpperInvariant((char)ch).ToString();
        return ((Keys)vk).ToString();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var t = Theme.Current;
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var inset = _recording ? 1.5f : 0.5f;
        var r = new RectangleF(inset, inset, Width - 1 - inset * 2, Height - 1 - inset * 2);
        using (var bg = new SolidBrush(t.Surface))
        using (var pen = new Pen(_recording ? t.Focus : t.Border, _recording ? 2f : 1f))
            Icons.DrawRounded(g, pen, bg, r, LogicalToDeviceUnits(5));

        string text;
        bool subtle;
        if (_recording)
        {
            text = _held == Mods.None ? "Type shortcut" : Shortcut.ModsText(_held) + "…";
            subtle = _held == Mods.None;
        }
        else
        {
            text = _shortcut?.Text ?? "Add shortcut";
            subtle = _shortcut is null;
        }
        var textRect = new Rectangle(0, 0, ShowsClear ? Width - ClearWidth + LogicalToDeviceUnits(4) : Width, Height);
        TextRenderer.DrawText(g, text, Theme.Small, textRect, subtle ? t.SubtleText : t.Text,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine);

        if (ShowsClear)
        {
            TextRenderer.DrawText(g, Theme.GlyphClear, ClearFont, ClearRect,
                _hoverClear ? t.Text : t.SubtleText, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        }
        if (Focused && !_recording && ShowFocusCues)
        {
            using var pen = new Pen(t.Focus, 1f) { DashStyle = DashStyle.Dot };
            var f = r; f.Inflate(-2, -2);
            Icons.DrawRounded(g, pen, null, f, LogicalToDeviceUnits(4));
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _tip.Dispose();
        base.Dispose(disposing);
    }

    [DllImport("user32.dll")] private static extern short GetKeyState(int nVirtKey);
    [DllImport("user32.dll")] private static extern uint MapVirtualKey(uint uCode, uint uMapType);
}
