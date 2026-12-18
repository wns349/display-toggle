namespace DisplayToggle.Core;

/// <summary>Why a shortcut can't be saved.</summary>
public abstract record ShortcutProblem
{
    public abstract string Message { get; }

    public sealed record NeedsModifier : ShortcutProblem
    {
        public override string Message => "Add Ctrl, Alt or Win (Shift alone isn't enough)";
    }

    public sealed record ReservedByApps : ShortcutProblem
    {
        public override string Message => "Reserved by apps; add Alt or Shift";
    }

    public sealed record UsedByWindows : ShortcutProblem
    {
        public override string Message => "Used by Windows";
    }

    public sealed record UsedByAction(string Name) : ShortcutProblem
    {
        public override string Message => $"Already used for {Name}";
    }

    public sealed record UsedByOtherApp : ShortcutProblem
    {
        public override string Message => "Already used by another app";
    }
}

/// <summary>Rules a shortcut must pass before it is saved. No Windows calls, so it can be tested anywhere.</summary>
public static class ShortcutRules
{
    /// <summary>Plain Ctrl+key combos that apps use everywhere. A global hotkey would take them from every app.</summary>
    public static readonly IReadOnlySet<string> ReservedCtrlKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "Q", "W", "C", "V", "X", "Z", "Y", "A", "S", "N", "T", "O", "P", "F", "H", "R",
    };

    /// <summary>Combos Windows itself handles (beyond Win+key, which Windows reserves almost entirely).</summary>
    private static readonly HashSet<(uint, Mods)> WindowsCombos = new()
    {
        (Vk.Tab, Mods.Alt), (Vk.Tab, Mods.Alt | Mods.Shift), (Vk.F4, Mods.Alt), (Vk.Escape, Mods.Alt),
        (Vk.Space, Mods.Alt), (Vk.Escape, Mods.Ctrl), (Vk.Escape, Mods.Ctrl | Mods.Shift),
        (Vk.Delete, Mods.Ctrl | Mods.Alt), (Vk.PrintScreen, Mods.None), (Vk.PrintScreen, Mods.Alt),
        ('D', Mods.Win | Mods.Ctrl), (Vk.F4, Mods.Win | Mods.Ctrl), (Vk.Left, Mods.Win | Mods.Ctrl),
        (Vk.Right, Mods.Win | Mods.Ctrl), (Vk.Enter, Mods.Win | Mods.Ctrl), ('O', Mods.Win | Mods.Ctrl),
        ('C', Mods.Win | Mods.Ctrl), ('V', Mods.Win | Mods.Ctrl), ('Q', Mods.Win | Mods.Ctrl),
        ('B', Mods.Win | Mods.Ctrl | Mods.Shift), ('R', Mods.Win | Mods.Alt), ('G', Mods.Win | Mods.Alt),
        ('B', Mods.Win | Mods.Alt), ('K', Mods.Win | Mods.Alt), (Vk.PrintScreen, Mods.Win | Mods.Alt),
        (Vk.Up, Mods.Win | Mods.Alt), (Vk.Down, Mods.Win | Mods.Alt),
    };

    /// <summary>Problems that depend on the combo alone.</summary>
    public static ShortcutProblem? BasicProblem(Shortcut sc)
    {
        var essential = Mods.Ctrl | Mods.Alt | Mods.Win;
        if ((sc.Mods & essential) == 0 && !Vk.IsFunctionKey(sc.Vk)) return new ShortcutProblem.NeedsModifier();
        // Windows keeps nearly every Win+key and Win+Shift+key for itself.
        if (sc.Mods is Mods.Win or (Mods.Win | Mods.Shift)) return new ShortcutProblem.UsedByWindows();
        if (WindowsCombos.Contains((sc.Vk, sc.Mods))) return new ShortcutProblem.UsedByWindows();
        if (sc.Mods == Mods.Ctrl && ReservedCtrlKeys.Contains(sc.KeyLabel)) return new ShortcutProblem.ReservedByApps();
        return null;
    }

    /// <summary>
    /// Full check: basic rules, then another of this app's shortcuts, then (when given) a live
    /// test of whether Windows lets this app register it.
    /// </summary>
    public static ShortcutProblem? Check(
        Shortcut sc,
        string forKey,
        IReadOnlyDictionary<string, Shortcut> existing,
        Func<string, string> nameForKey,
        Func<Shortcut, bool>? canRegister = null)
    {
        if (BasicProblem(sc) is { } basic) return basic;
        foreach (var (key, other) in existing)
        {
            if (key != forKey && other.SameCombo(sc)) return new ShortcutProblem.UsedByAction($"Toggle {nameForKey(key)}");
        }
        if (existing.TryGetValue(forKey, out var mine) && mine.SameCombo(sc)) return null; // already ours
        if (canRegister is not null && !canRegister(sc)) return new ShortcutProblem.UsedByOtherApp();
        return null;
    }
}
