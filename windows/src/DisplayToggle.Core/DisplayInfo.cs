namespace DisplayToggle.Core;

/// <summary>One display Windows can see (connected), whether or not it is turned on.</summary>
public sealed record DisplayInfo
{
    /// <summary>Stable across reboots and replugs into the same port (Windows' monitor device path).</summary>
    public required string Key { get; init; }

    /// <summary>The monitor's own name (its model), e.g. "DELL S2725QC".</summary>
    public required string Name { get; init; }

    /// <summary>The user's name for it, if they gave one.</summary>
    public string? Nickname { get; init; }

    public bool IsBuiltin { get; init; }
    public bool IsActive { get; init; }
    public int Width { get; init; }
    public int Height { get; init; }

    /// <summary>Model name, marked "(built-in)" for a laptop screen.</summary>
    public string ModelName =>
        IsBuiltin && !Name.Contains("built-in", StringComparison.OrdinalIgnoreCase) ? Name + " (built-in)" : Name;

    /// <summary>What to call the display everywhere: the nickname, else the model name.</summary>
    public string DisplayName => Nickname ?? ModelName;

    public string Resolution => $"{Width}×{Height}";

    /// <summary>"2560×1440" or "Off", after the model name when the title is a nickname.</summary>
    public string PanelSubtitle
    {
        get
        {
            var state = IsActive ? Resolution : "Off";
            return Nickname is null ? state : $"{ModelName} · {state}";
        }
    }

    /// <summary>"On · 2560×1440", after the model name when the title is a nickname.</summary>
    public string SettingsStatus
    {
        get
        {
            var state = IsActive ? $"On · {Resolution}" : "Off";
            return Nickname is null ? state : $"{ModelName} · {state}";
        }
    }
}
