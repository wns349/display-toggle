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

/// <summary>Loads and saves <see cref="AppSettings"/> as JSON. A missing or broken file gives defaults.</summary>
public sealed class SettingsStore
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };
    public string Path { get; }
    public AppSettings Settings { get; private set; } = new();

    public SettingsStore(string path) => Path = path;

    public static string DefaultPath() => System.IO.Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "DisplayToggle", "settings.json");

    public AppSettings Load()
    {
        try
        {
            Settings = File.Exists(Path)
                ? JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(Path), Options) ?? new AppSettings()
                : new AppSettings();
        }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            Settings = new AppSettings();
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

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Path)!);
            var tmp = Path + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(Settings, Options));
            File.Move(tmp, Path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // Settings are a convenience; never let a save failure take the app down.
        }
    }
}
