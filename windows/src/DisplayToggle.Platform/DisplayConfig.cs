using System.Runtime.InteropServices;
using DisplayToggle.Core;
using static DisplayToggle.Platform.Native;

namespace DisplayToggle.Platform;

/// <summary>
/// Turns displays off and on with the public SetDisplayConfig API.
///
/// Changes are applied without SDC_SAVE_TO_DATABASE, so Windows' saved layout is untouched:
/// a reboot, sign-out or replug puts back the layout the user set in Windows Settings,
/// which brings a turned-off monitor back, just like the macOS version's session scope.
/// </summary>
public static class DisplayConfig
{
    private const uint ApplyFlags = SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_ALLOW_CHANGES;

    /// <summary>The path and modes of displays this process turned off, to bring them back in the same spot.</summary>
    private static readonly Dictionary<string, (DISPLAYCONFIG_PATH_INFO Path, DISPLAYCONFIG_MODE_INFO? Source, DISPLAYCONFIG_MODE_INFO? Target)> Stash = new();

    private sealed record Layout(DISPLAYCONFIG_PATH_INFO[] Paths, DISPLAYCONFIG_MODE_INFO[] Modes);

    /// <summary>The whole layout from before displays were turned off.</summary>
    private static readonly LayoutMemory<Layout> Memory = new();

    /// <summary>Which displays are on, and everything about each that the user can change in Windows Settings.</summary>
    private static (List<string> On, string Signature) Describe(DISPLAYCONFIG_PATH_INFO[] active, DISPLAYCONFIG_MODE_INFO[] modes)
    {
        var parts = new SortedDictionary<string, string>(StringComparer.Ordinal);
        foreach (var p in active)
        {
            var m = ModeAt(modes, p.sourceInfo.modeInfoIdx);
            parts[KeyOf(p)] = m is { infoType: DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE } s
                ? $"{s.sourceWidth}x{s.sourceHeight}@{s.sourcePositionX},{s.sourcePositionY}" : "?";
            // Reported refresh rates can differ in the last digits: whole Hz are enough.
            var t = p.targetInfo;
            var hz = t.refreshRate.Denominator == 0 ? 0 : Math.Round((double)t.refreshRate.Numerator / t.refreshRate.Denominator);
            parts[KeyOf(p)] += $",{hz}Hz,r{t.rotation},s{t.scaling}";
        }
        return (parts.Keys.ToList(), string.Join("|", parts.Select(kv => kv.Key + "=" + kv.Value)));
    }

    /// <param name="on">The displays that are on now. Given, because Windows can lag behind.</param>
    private static void RememberChange(IReadOnlyCollection<string> on)
    {
        try
        {
            var (paths, modes) = Query(QDC_ONLY_ACTIVE_PATHS);
            Memory.Changed(on, Describe(paths, modes).Signature);
        }
        catch (DisplayConfigException) { /* the change itself worked; the old layout just won't be reused */ }
    }

    private static (DISPLAYCONFIG_PATH_INFO[] Paths, DISPLAYCONFIG_MODE_INFO[] Modes) Query(uint flags)
    {
        // The layout can change between the two calls; retry a few times when the buffer turns out too small.
        for (var attempt = 0; ; attempt++)
        {
            Check(GetDisplayConfigBufferSizes(flags, out var numPaths, out var numModes), "GetDisplayConfigBufferSizes");
            var paths = new DISPLAYCONFIG_PATH_INFO[numPaths];
            var modes = new DISPLAYCONFIG_MODE_INFO[numModes];
            // The topology id must be asked for with QDC_DATABASE_CURRENT, and only then.
            var topology = flags == QDC_DATABASE_CURRENT ? Marshal.AllocHGlobal(sizeof(int)) : IntPtr.Zero;
            int err;
            try { err = QueryDisplayConfig(flags, ref numPaths, paths, ref numModes, modes, topology); }
            finally { if (topology != IntPtr.Zero) Marshal.FreeHGlobal(topology); }
            if (err == 122 /* ERROR_INSUFFICIENT_BUFFER */ && attempt < 5) continue;
            Check(err, "QueryDisplayConfig");
            return (paths[..(int)numPaths], modes[..(int)numModes]);
        }
    }

    private static void Check(int err, string call)
    {
        if (err != ERROR_SUCCESS) throw new DisplayConfigException(call, err);
    }

    private static DISPLAYCONFIG_TARGET_DEVICE_NAME TargetName(LUID adapter, uint targetId)
    {
        var req = new DISPLAYCONFIG_TARGET_DEVICE_NAME
        {
            header = new DISPLAYCONFIG_DEVICE_INFO_HEADER
            {
                type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME,
                size = (uint)Marshal.SizeOf<DISPLAYCONFIG_TARGET_DEVICE_NAME>(),
                adapterId = adapter,
                id = targetId,
            },
            monitorFriendlyDeviceName = "",
            monitorDevicePath = "",
        };
        return DisplayConfigGetDeviceInfo(ref req) == ERROR_SUCCESS ? req : default;
    }

    /// <summary>Stable key: Windows' device path for the monitor on that connector (unique even for identical models).</summary>
    private static string KeyFor(LUID adapter, uint targetId, DISPLAYCONFIG_TARGET_DEVICE_NAME name) =>
        string.IsNullOrEmpty(name.monitorDevicePath)
            ? $"target:{adapter}:{targetId}"
            : name.monitorDevicePath.ToLowerInvariant();

    private static bool IsInternal(uint tech) =>
        tech is OUTPUT_TECH_INTERNAL or OUTPUT_TECH_LVDS or OUTPUT_TECH_DISPLAYPORT_EMBEDDED or OUTPUT_TECH_UDI_EMBEDDED;

    private static bool SameTarget(in DISPLAYCONFIG_PATH_INFO a, in DISPLAYCONFIG_PATH_INFO b) =>
        a.targetInfo.adapterId.Same(b.targetInfo.adapterId) && a.targetInfo.id == b.targetInfo.id;

    private static bool SameSource(in DISPLAYCONFIG_PATH_INFO a, in DISPLAYCONFIG_PATH_INFO b) =>
        a.sourceInfo.adapterId.Same(b.sourceInfo.adapterId) && a.sourceInfo.id == b.sourceInfo.id;

    private static string KeyOf(in DISPLAYCONFIG_PATH_INFO p) =>
        KeyFor(p.targetInfo.adapterId, p.targetInfo.id, TargetName(p.targetInfo.adapterId, p.targetInfo.id));

    /// <summary>Every connected monitor, on or off.</summary>
    public static List<DisplayTarget> List()
    {
        var (paths, modes) = Query(QDC_ALL_PATHS);
        var result = new List<DisplayTarget>();
        var seen = new HashSet<string>();
        // Active paths first, so a monitor's resolution comes from the path that is actually showing.
        foreach (var p in paths.OrderByDescending(p => (p.flags & DISPLAYCONFIG_PATH_ACTIVE) != 0))
        {
            if (p.targetInfo.targetAvailable == 0) continue;
            var name = TargetName(p.targetInfo.adapterId, p.targetInfo.id);
            var key = KeyFor(p.targetInfo.adapterId, p.targetInfo.id, name);
            if (!seen.Add(key)) continue;
            var active = (p.flags & DISPLAYCONFIG_PATH_ACTIVE) != 0;
            int w = 0, h = 0;
            if (active && p.sourceInfo.modeInfoIdx < modes.Length)
            {
                var m = modes[p.sourceInfo.modeInfoIdx];
                if (m.infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE) { w = (int)m.sourceWidth; h = (int)m.sourceHeight; }
            }
            var builtin = IsInternal(p.targetInfo.outputTechnology) || IsInternal(name.outputTechnology);
            var friendly = string.IsNullOrWhiteSpace(name.monitorFriendlyDeviceName)
                ? (builtin ? "Built-in Display" : DisplayNames.Fallback(key, p.targetInfo.id))
                : name.monitorFriendlyDeviceName.Trim();
            result.Add(new DisplayTarget(key, friendly, builtin, active, w, h, name.monitorDevicePath ?? ""));
        }
        return result;
    }

    /// <summary>Turns a monitor off. Refuses to leave no active display.</summary>
    public static void Disable(string key)
    {
        var (paths, modes) = Query(QDC_ONLY_ACTIVE_PATHS);
        var mine = paths.Where(p => KeyOf(p) == key).ToList();
        if (mine.Count == 0) return; // already off
        var keep = paths.Where(p => !mine.Any(m => SameTarget(m, p))).ToArray();
        if (keep.Length == 0) throw new InvalidOperationException("Refused: that would leave no active display.");

        var first = mine[0];
        Stash[key] = (first, ModeAt(modes, first.sourceInfo.modeInfoIdx), ModeAt(modes, first.targetInfo.modeInfoIdx));

        var (on, signature) = Describe(paths, modes);
        Memory.BeforeOff(on, signature, new Layout(paths, modes));

        var (newPaths, newModes) = Compact(keep, modes);
        MoveToOrigin(newModes); // when the main display is the one going off, another becomes main
        Check(SetDisplayConfig((uint)newPaths.Length, newPaths, (uint)newModes.Length, newModes, ApplyFlags), "SetDisplayConfig");
        RememberChange(on.Where(k => k != key).ToList());
    }

    /// <summary>
    /// Turns a monitor back on. In order of preference: the whole layout from before this process turned
    /// it off; the layout saved in Windows, when nothing else is off (after a crash, say); the monitor's
    /// own old spot; wherever Windows puts it.
    /// </summary>
    public static void Enable(string key)
    {
        var (paths, modes) = Query(QDC_ALL_PATHS);
        var active = paths.Where(p => (p.flags & DISPLAYCONFIG_PATH_ACTIVE) != 0).ToArray();
        if (active.Any(p => KeyOf(p) == key)) { Stash.Remove(key); return; }

        var candidates = paths.Where(p => p.targetInfo.targetAvailable != 0 && KeyOf(p) == key).ToList();
        if (candidates.Count == 0) throw new InvalidOperationException("That display is not connected.");

        var (on, signature) = Describe(active, modes);
        var wanted = on.Append(key).ToHashSet();
        if (Memory.For(wanted, signature) is { } before)
        {
            var (p, m) = Compact(before.Paths.Where(x => wanted.Contains(KeyOf(x))).ToArray(), before.Modes);
            MoveToOrigin(m);
            // Fewer paths than wanted: a driver restart renumbered the displays, so the old layout is no use.
            if (wanted.IsSubsetOf(p.Select(x => KeyOf(x)))
                && SetDisplayConfig((uint)p.Length, p, (uint)m.Length, m, ApplyFlags) == ERROR_SUCCESS && AreOn(wanted))
            {
                Stash.Remove(key);
                RememberChange(wanted);
                return;
            }
        }
        else if (!Stash.ContainsKey(key) && paths.Where(p => p.targetInfo.targetAvailable != 0).All(p => wanted.Contains(KeyOf(p)))
                 && SavedLayoutIs(wanted)
                 && SetDisplayConfig(0, null, 0, null, SDC_APPLY | SDC_USE_DATABASE_CURRENT) == ERROR_SUCCESS && AreOn(wanted))
        {
            RememberChange(wanted);
            return;
        }

        // A source (a "screen" of the graphics card) drives one monitor unless mirrored: pick a free one.
        var free = candidates.Where(c => !active.Any(a => SameSource(a, c))).ToList();
        if (free.Count == 0) free = candidates;

        var attempts = new List<Func<(DISPLAYCONFIG_PATH_INFO, DISPLAYCONFIG_MODE_INFO[])>>();
        if (Stash.TryGetValue(key, out var saved) && free.Any(f => SameSource(f, saved.Path) && SameTarget(f, saved.Path)))
        {
            // Same path as before, with its old resolution and position.
            attempts.Add(() =>
            {
                var p = saved.Path;
                var list = modes.ToList();
                p.sourceInfo.modeInfoIdx = Append(list, saved.Source);
                p.targetInfo.modeInfoIdx = Append(list, saved.Target);
                p.flags |= DISPLAYCONFIG_PATH_ACTIVE;
                return (p, list.ToArray());
            });
        }
        foreach (var c in free)
        {
            // Let Windows pick the resolution and position.
            attempts.Add(() =>
            {
                var p = c;
                p.sourceInfo.modeInfoIdx = DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
                p.targetInfo.modeInfoIdx = DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
                p.flags |= DISPLAYCONFIG_PATH_ACTIVE;
                return (p, modes);
            });
        }

        var last = 0;
        foreach (var attempt in attempts)
        {
            var (path, newModes) = attempt();
            var all = active.Append(path).ToArray();
            last = SetDisplayConfig((uint)all.Length, all, (uint)newModes.Length, newModes, ApplyFlags);
            if (last == ERROR_SUCCESS) { Stash.Remove(key); RememberChange(wanted); return; }
        }
        throw new DisplayConfigException("SetDisplayConfig", last);
    }

    private static bool AreOn(IReadOnlySet<string> keys) =>
        keys.IsSubsetOf(Query(QDC_ONLY_ACTIVE_PATHS).Paths.Select(p => KeyOf(p)));

    /// <summary>
    /// Whether the layout saved in Windows has exactly these displays on. This app's changes are never
    /// saved there, so it can differ from what is on now.
    /// </summary>
    private static bool SavedLayoutIs(IReadOnlySet<string> keys)
    {
        try
        {
            return keys.SetEquals(Query(QDC_DATABASE_CURRENT).Paths
                .Where(p => (p.flags & DISPLAYCONFIG_PATH_ACTIVE) != 0).Select(p => KeyOf(p)));
        }
        catch (DisplayConfigException) { return false; }
    }

    /// <summary>Windows needs a display at 0,0 (the main one). Without the old main display, the first one takes its place.</summary>
    private static void MoveToOrigin(DISPLAYCONFIG_MODE_INFO[] modes)
    {
        var sources = Enumerable.Range(0, modes.Length).Where(i => modes[i].infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE).ToList();
        if (sources.Count == 0 || sources.Any(i => modes[i].sourcePositionX == 0 && modes[i].sourcePositionY == 0)) return;
        var (x, y) = (modes[sources[0]].sourcePositionX, modes[sources[0]].sourcePositionY);
        foreach (var i in sources) { modes[i].sourcePositionX -= x; modes[i].sourcePositionY -= y; }
    }

    /// <summary>
    /// Sizes of the native structs as .NET lays them out, with the sizes Windows expects.
    /// A mismatch would make every display call fail or misread data.
    /// </summary>
    public static IEnumerable<(string Name, int Actual, int Expected)> StructSizes() => new[]
    {
        ("DISPLAYCONFIG_PATH_INFO", Marshal.SizeOf<DISPLAYCONFIG_PATH_INFO>(), 72),
        ("DISPLAYCONFIG_MODE_INFO", Marshal.SizeOf<DISPLAYCONFIG_MODE_INFO>(), 64),
        ("DISPLAYCONFIG_TARGET_DEVICE_NAME", Marshal.SizeOf<DISPLAYCONFIG_TARGET_DEVICE_NAME>(), 420),
    };

    /// <summary>Puts back the layout saved in Windows Settings for the monitors connected now.</summary>
    public static void RestoreSavedLayout()
    {
        Memory.Clear();
        Check(SetDisplayConfig(0, null, 0, null, SDC_APPLY | SDC_USE_DATABASE_CURRENT), "SetDisplayConfig");
    }

    private static DISPLAYCONFIG_MODE_INFO? ModeAt(DISPLAYCONFIG_MODE_INFO[] modes, uint idx) =>
        idx < modes.Length ? modes[idx] : null;

    private static uint Append(List<DISPLAYCONFIG_MODE_INFO> modes, DISPLAYCONFIG_MODE_INFO? m)
    {
        if (m is null) return DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
        modes.Add(m.Value);
        return (uint)(modes.Count - 1);
    }

    /// <summary>Keeps only the modes these paths use, and renumbers the paths' mode indexes.</summary>
    private static (DISPLAYCONFIG_PATH_INFO[], DISPLAYCONFIG_MODE_INFO[]) Compact(DISPLAYCONFIG_PATH_INFO[] paths, DISPLAYCONFIG_MODE_INFO[] modes)
    {
        var newModes = new List<DISPLAYCONFIG_MODE_INFO>();
        var map = new Dictionary<uint, uint>();
        uint Remap(uint idx)
        {
            if (idx >= modes.Length) return idx;
            if (!map.TryGetValue(idx, out var n)) { n = (uint)newModes.Count; newModes.Add(modes[idx]); map[idx] = n; }
            return n;
        }
        var newPaths = paths.Select(p =>
        {
            p.sourceInfo.modeInfoIdx = Remap(p.sourceInfo.modeInfoIdx);
            p.targetInfo.modeInfoIdx = Remap(p.targetInfo.modeInfoIdx);
            return p;
        }).ToArray();
        return (newPaths, newModes.ToArray());
    }
}

/// <summary>The real backend for <see cref="DisplayManager"/>.</summary>
public sealed class WindowsDisplayBackend : IDisplayBackend
{
    public List<DisplayTarget> List() => DisplayConfig.List();
    public void Disable(string key) => DisplayConfig.Disable(key);
    public void Enable(string key) => DisplayConfig.Enable(key);
    public void RestoreSavedLayout() => DisplayConfig.RestoreSavedLayout();
}

public sealed class DisplayConfigException : Exception
{
    public int Code { get; }

    public DisplayConfigException(string call, int code) : base($"{call} failed: {Describe(code)}") => Code = code;

    private static string Describe(int code) => code switch
    {
        5 => "access denied (is the screen locked, or is this a remote session?)",
        31 => "the graphics driver refused the layout (error 31)",
        87 => "invalid layout (error 87)",
        1610 => "the display configuration changed while applying it (error 1610)",
        50 => "not supported by this graphics driver (error 50)",
        _ => $"error {code}",
    };
}
