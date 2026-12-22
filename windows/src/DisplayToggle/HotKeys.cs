using System.Runtime.InteropServices;
using DisplayToggle.Core;

namespace DisplayToggle;

/// <summary>
/// Global shortcuts through Win32 RegisterHotKey: one per display, toggling it.
/// RegisterHotKey fails when another app already holds the combo, which is how conflicts are found.
/// </summary>
internal sealed class HotKeys : NativeWindow, IDisposable
{
    private const int WM_HOTKEY = 0x0312;
    private const uint MOD_NOREPEAT = 0x4000;
    private const int TestId = 0xBFFF;

    private readonly SettingsStore _store;
    private readonly Action<string> _onToggle;
    private readonly Dictionary<int, string> _registered = new(); // hotkey id → display key
    private bool _suspended;

    /// <summary>Display keys whose saved shortcut couldn't be registered (taken by another app).</summary>
    public HashSet<string> Failed { get; } = new();
    public event Action? Changed;

    public HotKeys(SettingsStore store, Action<string> onToggle)
    {
        _store = store;
        _onToggle = onToggle;
        // A message-only window (parent HWND_MESSAGE) is enough to receive WM_HOTKEY.
        CreateHandle(new CreateParams { Parent = new IntPtr(-3) });
    }

    public Shortcut? Get(string key) => _store.Settings.Shortcuts.GetValueOrDefault(key);
    public IReadOnlyDictionary<string, Shortcut> All => _store.Settings.Shortcuts;

    /// <summary>Saves (or clears, with null) the shortcut for a display and re-registers everything.</summary>
    public void Set(string key, Shortcut? sc)
    {
        if (sc is null) _store.Settings.Shortcuts.Remove(key);
        else _store.Settings.Shortcuts[key] = sc;
        _store.Save();
        RegisterAll();
    }

    /// <summary>Paused while a shortcut is being recorded, so pressing one records it instead of firing it.</summary>
    public void SetSuspended(bool value)
    {
        _suspended = value;
        RegisterAll();
    }

    public void RegisterAll()
    {
        foreach (var id in _registered.Keys) UnregisterHotKey(Handle, id);
        _registered.Clear();
        Failed.Clear();
        if (!_suspended)
        {
            var id = 1;
            foreach (var (key, sc) in _store.Settings.Shortcuts)
            {
                if (RegisterHotKey(Handle, id, (uint)sc.Mods | MOD_NOREPEAT, sc.Vk)) _registered[id] = key;
                else Failed.Add(key);
                id++;
            }
        }
        Changed?.Invoke();
    }

    /// <summary>Tries again to register the shortcuts another app held.</summary>
    public void RetryFailed()
    {
        if (!_suspended && Failed.Count > 0) RegisterAll();
    }

    /// <summary>Whether Windows lets this app take the combo right now (it is let go again at once).</summary>
    public bool CanRegister(Shortcut sc)
    {
        if (!RegisterHotKey(Handle, TestId, (uint)sc.Mods | MOD_NOREPEAT, sc.Vk)) return false;
        UnregisterHotKey(Handle, TestId);
        return true;
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_HOTKEY && _registered.TryGetValue(m.WParam.ToInt32(), out var key))
        {
            _onToggle(key);
            return;
        }
        base.WndProc(ref m);
    }

    public void Dispose()
    {
        foreach (var id in _registered.Keys) UnregisterHotKey(Handle, id);
        _registered.Clear();
        DestroyHandle();
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
