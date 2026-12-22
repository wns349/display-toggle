using System.Text.Json;

namespace DisplayToggle.Core;

/// <summary>Everything the app remembers between runs. Display on/off state is not kept, except to undo a crash.</summary>
public sealed class AppSettings
{
    /// <summary>Display key → shortcut that toggles it.</summary>
    public Dictionary<string, Shortcut> Shortcuts { get; set; } = new();

    /// <summary>Display key → nickname.</summary>
    public Dictionary<string, string> Nicknames { get; set; } = new();

    /// <summary>Displays seen before (key → model name), so they stay listed while unplugged.</summary>
    public Dictionary<string, string> KnownDisplays { get; set; } = new();

    /// <summary>Displays this app has turned off and not yet back on. Turned back on at launch, after a crash or force-quit.</summary>
    public List<string> TurnedOff { get; set; } = new();
}

/// <summary>Loads and saves <see cref="AppSettings"/> as JSON. A missing file gives defaults; so does a broken one, which is kept as settings.json.bad.</summary>
public sealed class SettingsStore
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };
    public string Path { get; }
    public AppSettings Settings { get; private set; } = new();

    /// <summary>The file on disk is damaged: keep a copy of it before the first save replaces it.</summary>
    private bool _keepUnreadable;
    /// <summary>The file on disk was locked, and is probably fine: don't replace it before reading it.</summary>
    private bool _locked;

    public SettingsStore(string path) => Path = path;

    /// <summary>Where a settings file that couldn't be read is kept.</summary>
    public string UnreadablePath => Path + ".bad";

    public static string DefaultPath() => System.IO.Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "DisplayToggle", "settings.json");

    public AppSettings Load()
    {
        try
        {
            _keepUnreadable = _locked = false;
            Settings = File.Exists(Path)
                ? JsonSerializer.Deserialize<AppSettings>(ReadWithRetry(), Options) ?? new AppSettings()
                : new AppSettings();
        }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            Settings = new AppSettings();
            _keepUnreadable = e is JsonException;
            _locked = !_keepUnreadable;
        }
        Settings.Shortcuts ??= new();
        Settings.Nicknames ??= new();
        Settings.KnownDisplays ??= new();
        Settings.TurnedOff ??= new();
        // Also cuts nicknames saved over the limit.
        Settings.Nicknames = Settings.Nicknames
            .Select(kv => (kv.Key, Value: Nicknames.Clean(kv.Value)))
            .Where(kv => kv.Value is not null)
            .ToDictionary(kv => kv.Key, kv => kv.Value!);
        Settings.Shortcuts = Settings.Shortcuts.Where(kv => kv.Value is not null).ToDictionary(kv => kv.Key, kv => kv.Value);
        return Settings;
    }

    /// <summary>At sign-in a virus scanner or backup tool can hold the file for a moment.</summary>
    private string ReadWithRetry()
    {
        for (var attempt = 1; ; attempt++)
        {
            try { return File.ReadAllText(Path); }
            catch (Exception e) when ((e is IOException or UnauthorizedAccessException) && attempt < 10) { Thread.Sleep(200); }
        }
    }

    /// <summary>
    /// If the file was locked at launch, tries to read it now and adds what it holds to the current
    /// settings; anything set since launch wins. Returns true when it did.
    /// </summary>
    public bool RetryLoad()
    {
        if (!_locked) return false;
        AppSettings? old = null;
        try { if (File.Exists(Path)) old = JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(Path), Options); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
        catch (JsonException) { _keepUnreadable = true; }
        _locked = false;
        if (old is null) return false;
        foreach (var (k, v) in old.Shortcuts ?? new()) if (v is not null) Settings.Shortcuts.TryAdd(k, v);
        foreach (var (k, v) in old.Nicknames ?? new()) if (Nicknames.Clean(v) is { } name) Settings.Nicknames.TryAdd(k, name);
        foreach (var (k, v) in old.KnownDisplays ?? new()) Settings.KnownDisplays.TryAdd(k, v);
        Settings.TurnedOff = Settings.TurnedOff.Union(old.TurnedOff ?? new()).ToList();
        return true;
    }

    public void Save()
    {
        try
        {
            if (_locked && !RetryLoad() && _locked) return; // still locked: keep what's on disk
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Path)!);
            var tmp = Path + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(Settings, Options));
            if (_keepUnreadable && File.Exists(Path)) File.Move(Path, UnreadablePath, overwrite: true);
            _keepUnreadable = false;
            File.Move(tmp, Path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // Settings are a convenience; never let a save failure take the app down.
        }
    }
}
