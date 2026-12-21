namespace DisplayToggle.Core;

/// <summary>
/// Remembers the desktop layout from before this app turned displays off, so turning them back on puts
/// everything back: positions, the main display, mirroring. Windows moves the other displays when one
/// goes off, so the one display's old position isn't enough. No Windows calls, so it can be tested anywhere.
/// </summary>
/// <typeparam name="T">The layout as the display API gives it.</typeparam>
public sealed class LayoutMemory<T> where T : class
{
    private T? _layout;
    private HashSet<string> _displays = new();
    private string _expected = "";

    /// <summary>
    /// Before turning a display off. <paramref name="on"/> are the displays that are on, and
    /// <paramref name="signature"/> says how they are laid out.
    /// </summary>
    public void BeforeOff(IReadOnlyCollection<string> on, string signature, T layout)
    {
        // With others already off, the layout from before the first one is the one to go back to,
        // unless the user has rearranged or added displays since.
        if (_layout is not null && signature == _expected && _displays.IsSupersetOf(on)) return;
        _layout = layout;
        _displays = on.ToHashSet();
    }

    /// <summary>After each change this app made: how the displays are laid out now.</summary>
    public void Changed(IReadOnlyCollection<string> on, string signature)
    {
        _expected = signature;
        if (_displays.SetEquals(on)) _layout = null; // everything is back
    }

    /// <summary>The layout was replaced as a whole: there is nothing to go back to.</summary>
    public void Clear() => _layout = null;

    /// <summary>
    /// The remembered layout if it covers every display in <paramref name="wanted"/> (it can have more:
    /// leave those out), or null when there is none or the user changed something since.
    /// </summary>
    public T? For(IReadOnlyCollection<string> wanted, string signature) =>
        _layout is not null && signature == _expected && _displays.IsSupersetOf(wanted) ? _layout : null;
}
