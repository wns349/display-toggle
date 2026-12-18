using System.Globalization;

namespace DisplayToggle.Core;

public static class Nicknames
{
    public const int MaxLength = 24;

    /// <summary>Number of user-visible characters (an emoji counts as one).</summary>
    public static int Length(string s) => new StringInfo(s).LengthInTextElements;

    /// <summary>The first <paramref name="max"/> user-visible characters.</summary>
    public static string Truncate(string s, int max = MaxLength)
    {
        var info = new StringInfo(s);
        return info.LengthInTextElements <= max ? s : info.SubstringByTextElements(0, max);
    }

    /// <summary>Trimmed and cut to <see cref="MaxLength"/>; null when nothing is left.</summary>
    public static string? Clean(string? raw)
    {
        if (raw is null) return null;
        var s = Truncate(raw.Trim()).Trim();
        return s.Length == 0 ? null : s;
    }
}
