using System.Text.Json.Serialization;

namespace DisplayToggle.Core;

/// <summary>Modifier flags, with the same values as Win32 RegisterHotKey (MOD_ALT, MOD_CONTROL, ...).</summary>
[Flags]
public enum Mods : uint
{
    None = 0,
    Alt = 0x1,
    Ctrl = 0x2,
    Shift = 0x4,
    Win = 0x8,
}

/// <summary>A recorded keyboard shortcut: a Win32 virtual-key code plus modifiers.</summary>
public sealed record Shortcut(uint Vk, Mods Mods, string KeyLabel)
{
    [JsonIgnore]
    public string Text => ModsText(Mods) + KeyLabel;

    /// <summary>"Ctrl+Alt+" etc., in the usual Windows order.</summary>
    public static string ModsText(Mods m)
    {
        var s = "";
        if (m.HasFlag(Mods.Ctrl)) s += "Ctrl+";
        if (m.HasFlag(Mods.Alt)) s += "Alt+";
        if (m.HasFlag(Mods.Shift)) s += "Shift+";
        if (m.HasFlag(Mods.Win)) s += "Win+";
        return s;
    }

    /// <summary>Same key and modifiers (the label is only for display).</summary>
    public bool SameCombo(Shortcut other) => Vk == other.Vk && Mods == other.Mods;
}

/// <summary>Virtual-key codes the rules need.</summary>
public static class Vk
{
    public const uint Back = 0x08, Tab = 0x09, Enter = 0x0D, Escape = 0x1B, Space = 0x20;
    public const uint PageUp = 0x21, PageDown = 0x22, End = 0x23, Home = 0x24;
    public const uint Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28;
    public const uint PrintScreen = 0x2C, Insert = 0x2D, Delete = 0x2E;
    public const uint F1 = 0x70, F4 = 0x73, F24 = 0x87;

    public static bool IsFunctionKey(uint vk) => vk >= F1 && vk <= F24;

    /// <summary>Label for keys whose name doesn't depend on the keyboard layout; null otherwise.</summary>
    public static string? FixedLabel(uint vk) => vk switch
    {
        >= 0x41 and <= 0x5A => ((char)vk).ToString(),          // A–Z
        >= 0x30 and <= 0x39 => ((char)vk).ToString(),          // 0–9
        >= F1 and <= F24 => $"F{vk - F1 + 1}",
        >= 0x60 and <= 0x69 => $"Num {vk - 0x60}",
        Back => "Backspace", Tab => "Tab", Enter => "Enter", Escape => "Esc", Space => "Space",
        PageUp => "PgUp", PageDown => "PgDn", End => "End", Home => "Home",
        Left => "←", Up => "↑", Right => "→", Down => "↓",
        PrintScreen => "PrtSc", Insert => "Ins", Delete => "Del",
        0x13 => "Pause",
        _ => null,
    };
}
