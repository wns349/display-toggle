using DisplayToggle.Core;

public class ShortcutRulesTests
{
    private static Shortcut S(char key, Mods mods) => new(key, mods, key.ToString());
    private static Shortcut S(uint vk, Mods mods) => new(vk, mods, Vk.FixedLabel(vk) ?? "?");
    private static ShortcutProblem? Basic(Shortcut s) => ShortcutRules.BasicProblem(s);

    [Fact] public void CtrlAltLetterIsFine() => Assert.Null(Basic(S('D', Mods.Ctrl | Mods.Alt)));
    [Fact] public void FunctionKeyAloneIsFine() => Assert.Null(Basic(S(Vk.F1 + 7, Mods.None)));
    [Fact] public void PlainKeyNeedsModifier() => Assert.IsType<ShortcutProblem.NeedsModifier>(Basic(S('D', Mods.None)));
    [Fact] public void ShiftAloneNeedsModifier() => Assert.IsType<ShortcutProblem.NeedsModifier>(Basic(S('D', Mods.Shift)));
    [Fact] public void CtrlCIsReserved() => Assert.IsType<ShortcutProblem.ReservedByApps>(Basic(S('C', Mods.Ctrl)));
    [Fact] public void CtrlShiftCIsFine() => Assert.Null(Basic(S('C', Mods.Ctrl | Mods.Shift)));
    [Fact] public void WinLetterIsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S('L', Mods.Win)));
    [Fact] public void WinShiftLetterIsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S('S', Mods.Win | Mods.Shift)));
    [Fact] public void AltTabIsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S(Vk.Tab, Mods.Alt)));
    [Fact] public void AltF4IsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S(Vk.F4, Mods.Alt)));
    [Fact] public void CtrlAltDelIsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S(Vk.Delete, Mods.Ctrl | Mods.Alt)));
    [Fact] public void WinCtrlDIsWindows() => Assert.IsType<ShortcutProblem.UsedByWindows>(Basic(S('D', Mods.Win | Mods.Ctrl)));
    [Fact] public void WinCtrlAltLetterIsFine() => Assert.Null(Basic(S('M', Mods.Win | Mods.Ctrl | Mods.Alt)));

    [Fact]
    public void TextReadsLikeWindows()
    {
        Assert.Equal("Ctrl+Alt+D", S('D', Mods.Ctrl | Mods.Alt).Text);
        Assert.Equal("Ctrl+Alt+Shift+Win+F8", S(Vk.F1 + 7, Mods.Ctrl | Mods.Alt | Mods.Shift | Mods.Win).Text);
    }

    [Fact]
    public void AnotherDisplaysShortcutIsReported()
    {
        var existing = new Dictionary<string, Shortcut> { ["dell"] = S('D', Mods.Ctrl | Mods.Alt) };
        var p = ShortcutRules.Check(S('D', Mods.Ctrl | Mods.Alt), "laptop", existing, k => k == "dell" ? "Left Dell" : k);
        Assert.Equal("Already used for Toggle Left Dell", p?.Message);
    }

    [Fact]
    public void ReRecordingYourOwnShortcutIsFine()
    {
        var existing = new Dictionary<string, Shortcut> { ["dell"] = S('D', Mods.Ctrl | Mods.Alt) };
        Assert.Null(ShortcutRules.Check(S('D', Mods.Ctrl | Mods.Alt), "dell", existing, k => k, _ => false));
    }

    [Fact]
    public void TakenByAnotherAppIsReported()
    {
        var p = ShortcutRules.Check(S('D', Mods.Ctrl | Mods.Alt), "dell", new Dictionary<string, Shortcut>(), k => k, _ => false);
        Assert.IsType<ShortcutProblem.UsedByOtherApp>(p);
    }
}
