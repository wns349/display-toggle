using System.Text.RegularExpressions;

namespace DisplayToggle.Core;

public static class DisplayNames
{
    /// <summary>
    /// Name for a monitor that reports none (generic or virtual monitors): numbered from its
    /// device path ("...&uid1#..." gives "Display 2"), else from Windows' target id, so the name
    /// doesn't change when the list order does.
    /// </summary>
    public static string Fallback(string key, uint targetId)
    {
        var m = Regex.Match(key, @"[#&]uid(\d+)#", RegexOptions.IgnoreCase);
        var n = m.Success && long.TryParse(m.Groups[1].Value, out var uid) && uid < 1000 ? uid + 1 : targetId + 1L;
        return $"Display {n}";
    }
}
