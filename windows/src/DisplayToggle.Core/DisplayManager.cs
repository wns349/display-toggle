namespace DisplayToggle.Core;

/// <summary>A monitor Windows can see right now, as the display API reports it.</summary>
public sealed record DisplayTarget(
    string Key, string Name, bool IsBuiltin, bool IsActive, int Width, int Height, string DevicePath = "");

/// <summary>The calls that actually change displays (DisplayConfig on Windows; fakes in tests).</summary>
public interface IDisplayBackend
{
    List<DisplayTarget> List();
    void Disable(string key);
    void Enable(string key);
    /// <summary>Put back the layout saved in Windows Settings.</summary>
    void RestoreSavedLayout();
}

/// <summary>
/// The app's view of the displays: lists them, turns them on and off through
/// an <see cref="IDisplayBackend"/>, and keeps the last-display guard. Call it from one thread
/// (the UI thread in the app), so two shortcuts are always handled one after the other.
/// </summary>
public sealed class DisplayManager
{
    private readonly SettingsStore _store;
    private readonly LastDisplayGuard _guard = new();
    private readonly IDisplayBackend _backend;

    public IReadOnlyList<DisplayInfo> Displays { get; private set; } = Array.Empty<DisplayInfo>();
    /// <summary>What went wrong with the last on/off, else with reading the displays; null when all is well.</summary>
    public string? LastError { get => _actionError ?? _readError; private set => _actionError = value; }
    private string? _actionError;
    private string? _readError;
    public event Action? Changed;

    public DisplayManager(SettingsStore store, IDisplayBackend backend)
    {
        _store = store;
        _backend = backend;
    }

    private AppSettings S => _store.Settings;

    public bool HasDisabled => Displays.Any(d => !d.IsActive);

    /// <summary>Forgets the last on/off error, so an old one isn't shown when a window opens.</summary>
    public void ClearError() => _actionError = null;

    /// <summary>Reads the displays again. Returns false when Windows didn't answer; the last list is kept.</summary>
    public bool Refresh()
    {
        List<DisplayTarget> targets;
        try { targets = _backend.List(); }
        catch (Exception e) { _readError = e.Message; Changed?.Invoke(); return false; }
        _readError = null;

        var result = targets
            .Select(t => new DisplayInfo
            {
                Key = t.Key, Name = t.Name, Nickname = S.Nicknames.GetValueOrDefault(t.Key),
                IsBuiltin = t.IsBuiltin, IsActive = t.IsActive, Width = t.Width, Height = t.Height,
            })
            // Built-in first, then by model name (not nickname, so renaming doesn't move rows).
            .OrderBy(d => d.IsBuiltin ? 0 : 1).ThenBy(d => d.Name, StringComparer.CurrentCultureIgnoreCase).ThenBy(d => d.Key)
            .ToList();

        var dirty = false;
        foreach (var d in result.Where(d => !d.IsBuiltin))
        {
            if (S.KnownDisplays.GetValueOrDefault(d.Key) != d.Name) { S.KnownDisplays[d.Key] = d.Name; dirty = true; }
        }
        // A display Windows brought back by itself (replug, sign-in) no longer needs restoring. One just
        // turned off can still be listed as active for a moment; that one does.
        dirty |= S.TurnedOff.RemoveAll(k => !_guard.IsTurningOff(k) && result.Any(d => d.Key == k && d.IsActive)) > 0;
        if (dirty) _store.Save();

        _guard.Prune(result);
        Displays = result;
        Changed?.Invoke();
        return true;
    }

    public bool CanDisable(DisplayInfo d) => _guard.CanDisable(d.Key, Displays);

    /// <summary>Turns a display on or off. Returns false (and sets <see cref="LastError"/>) when refused or failed.</summary>
    public bool SetEnabled(string key, bool on)
    {
        var d = Displays.FirstOrDefault(x => x.Key == key);
        if (d is null) { LastError = "That display is not connected."; Changed?.Invoke(); return false; }
        if (!on && !CanDisable(d))
        {
            LastError = d.IsActive ? "Refused: that would leave no active display." : null;
            Changed?.Invoke();
            return !d.IsActive;
        }
        try
        {
            if (on)
            {
                _backend.Enable(key);
                _guard.MarkOn(key);
                if (S.TurnedOff.Remove(key)) _store.Save();
            }
            else
            {
                // Saved first, so a crash right after still brings it back at the next launch.
                if (!S.TurnedOff.Contains(key)) { S.TurnedOff.Add(key); _store.Save(); }
                _guard.MarkTurningOff(key);
                _backend.Disable(key);
            }
            LastError = null;
            return true;
        }
        catch (Exception e)
        {
            if (!on) { _guard.MarkOn(key); if (S.TurnedOff.Remove(key)) _store.Save(); }
            LastError = e.Message;
            return false;
        }
        finally
        {
            Refresh();
        }
    }

    public bool Toggle(string key)
    {
        Refresh();
        var d = Displays.FirstOrDefault(x => x.Key == key);
        return d is not null && SetEnabled(key, !d.IsActive);
    }

    /// <summary>"Turn All On": every connected display that is off.</summary>
    public void EnableAll()
    {
        Refresh();
        foreach (var d in Displays.Where(d => !d.IsActive).ToList()) SetEnabled(d.Key, true);
        if (HasDisabled) TryRestoreSavedLayout();
    }

    /// <summary>
    /// Turns back on the displays this app turned off: at quit, and at launch after a crash or force-quit.
    /// Displays the user turned off in Windows Settings are left alone.
    /// Returns false, and still remembers them, when Windows didn't answer or one is still off: try again later.
    /// </summary>
    /// <param name="only">Just these displays; null for all.</param>
    public bool RestoreTurnedOff(IReadOnlyCollection<string>? only = null)
    {
        bool Mine(string k) => only is null || only.Contains(k);
        if (!Refresh()) return false;
        if (!S.TurnedOff.Any(Mine)) return true;
        // One just turned off can still be listed as on, and turning it on would do nothing: let Windows catch up.
        for (var i = 0; i < 10 && Displays.Any(d => d.IsActive && Mine(d.Key) && _guard.IsTurningOff(d.Key)); i++)
        {
            Thread.Sleep(100);
            Refresh();
        }
        foreach (var key in S.TurnedOff.Where(Mine).ToList())
        {
            if (Displays.Any(d => d.Key == key && (!d.IsActive || _guard.IsTurningOff(key)))) SetEnabled(key, true);
        }
        if (Displays.Any(d => S.TurnedOff.Contains(d.Key) && Mine(d.Key) && !d.IsActive)) TryRestoreSavedLayout();
        if (_readError is not null) return false;
        S.TurnedOff.RemoveAll(k => Mine(k) && Displays.All(d => d.Key != k || d.IsActive)); // unplugged ones: Windows restores them on replug
        _store.Save();
        return !S.TurnedOff.Any(Mine);
    }

    private void TryRestoreSavedLayout()
    {
        try { _backend.RestoreSavedLayout(); } catch (Exception e) { LastError = e.Message; }
        Refresh();
    }

    // Nicknames

    public string? Nickname(string key) => S.Nicknames.GetValueOrDefault(key);

    public void SetNickname(string key, string? raw)
    {
        var clean = Nicknames.Clean(raw);
        if (S.Nicknames.GetValueOrDefault(key) == clean) return;
        if (clean is null) S.Nicknames.Remove(key); else S.Nicknames[key] = clean;
        _store.Save();
        Refresh();
    }

    /// <summary>Name for a display key, connected or not: nickname, else model name.</summary>
    public string NameFor(string key) =>
        Nickname(key) ?? Displays.FirstOrDefault(d => d.Key == key)?.ModelName ?? S.KnownDisplays.GetValueOrDefault(key) ?? "display";

    /// <summary>Known displays that are not connected now.</summary>
    public IEnumerable<string> UnpluggedKeys() =>
        S.KnownDisplays.Keys.Where(k => Displays.All(d => d.Key != k))
            .OrderBy(k => S.KnownDisplays[k], StringComparer.CurrentCultureIgnoreCase).ThenBy(k => k);

    public string KnownName(string key) => S.KnownDisplays.GetValueOrDefault(key) ?? key;

    /// <summary>Forget an unplugged display, its nickname and its shortcut.</summary>
    public void Forget(string key)
    {
        S.KnownDisplays.Remove(key);
        S.Nicknames.Remove(key);
        S.Shortcuts.Remove(key);
        _store.Save();
        Refresh();
    }
}
