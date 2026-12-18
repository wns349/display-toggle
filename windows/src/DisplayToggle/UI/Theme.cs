using Microsoft.Win32;

namespace DisplayToggle.UI;

/// <summary>Light or dark colors, following Windows' "app mode" setting. Black and white, like the icon.</summary>
internal sealed class Theme
{
    public bool Dark { get; }
    public Color Background { get; }
    public Color Surface { get; }      // grouped section background
    public Color Border { get; }
    public Color Text { get; }
    public Color SubtleText { get; }
    public Color Hover { get; }
    public Color SwitchOn { get; }     // filled switch track
    public Color SwitchKnobOn { get; }
    public Color SwitchOff { get; }    // outline and knob of an off switch
    public Color Error { get; }
    public Color Focus { get; }

    private Theme(bool dark)
    {
        Dark = dark;
        Background = dark ? Color.FromArgb(32, 32, 32) : Color.FromArgb(243, 243, 243);
        Surface = dark ? Color.FromArgb(43, 43, 43) : Color.White;
        Border = dark ? Color.FromArgb(64, 64, 64) : Color.FromArgb(224, 224, 224);
        Text = dark ? Color.FromArgb(245, 245, 245) : Color.FromArgb(22, 22, 24);
        SubtleText = dark ? Color.FromArgb(160, 160, 160) : Color.FromArgb(110, 110, 110);
        Hover = dark ? Color.FromArgb(60, 60, 60) : Color.FromArgb(232, 232, 232);
        SwitchOn = dark ? Color.FromArgb(245, 245, 245) : Color.FromArgb(22, 22, 24);
        SwitchKnobOn = dark ? Color.FromArgb(22, 22, 24) : Color.White;
        SwitchOff = dark ? Color.FromArgb(170, 170, 170) : Color.FromArgb(120, 120, 120);
        Error = dark ? Color.FromArgb(255, 110, 100) : Color.FromArgb(196, 43, 28);
        Focus = dark ? Color.FromArgb(245, 245, 245) : Color.FromArgb(22, 22, 24);
    }

    public static Theme Current { get; private set; } = Load();

    public static Theme Load() => Current = new Theme(!ReadFlag("AppsUseLightTheme", 1));

    /// <summary>Taskbar (system) theme, which can differ from the app theme: decides the tray icon color.</summary>
    public static bool TaskbarIsLight => ReadFlag("SystemUsesLightTheme", 0);

    private static bool ReadFlag(string name, int fallback)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            return (key?.GetValue(name) as int? ?? fallback) != 0;
        }
        catch { return fallback != 0; }
    }

    public static readonly Font Body = new("Segoe UI", 9.75f);
    public static readonly Font Small = new("Segoe UI", 8.25f);
    public static readonly Font Header = new("Segoe UI Semibold", 10.5f);
    public static readonly Font SectionHeader = new("Segoe UI Semibold", 9.75f);

    /// <summary>Segoe Fluent Icons on Windows 11, Segoe MDL2 Assets on Windows 10.</summary>
    public static readonly Font Glyphs = new(FontExists("Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets", 11f);

    public const string GlyphMonitor = "\uE7F4";
    public const string GlyphLaptop = "\uE7F8";
    public const string GlyphEdit = "\uE70F";
    public const string GlyphClear = "\uE711";

    private static bool FontExists(string name)
    {
        using var f = new Font(name, 10f);
        return string.Equals(f.Name, name, StringComparison.OrdinalIgnoreCase);
    }
}
