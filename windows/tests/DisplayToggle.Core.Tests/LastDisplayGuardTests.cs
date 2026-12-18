using DisplayToggle.Core;

public class LastDisplayGuardTests
{
    private static DisplayInfo D(string key, bool active = true) =>
        new() { Key = key, Name = key, IsActive = active, Width = 1920, Height = 1080 };

    [Fact]
    public void CanTurnOffOneOfTwo()
    {
        var g = new LastDisplayGuard();
        Assert.True(g.CanDisable("a", new[] { D("a"), D("b") }));
    }

    [Fact]
    public void NeverTheLastActiveDisplay()
    {
        var g = new LastDisplayGuard();
        Assert.False(g.CanDisable("a", new[] { D("a"), D("b", active: false) }));
        Assert.False(g.CanDisable("a", new[] { D("a") }));
    }

    [Fact]
    public void TwoQuickShortcutsCannotTurnOffBoth()
    {
        // Windows may still list "a" as active right after it was turned off.
        var g = new LastDisplayGuard();
        var displays = new[] { D("a"), D("b") };
        Assert.True(g.CanDisable("a", displays));
        g.MarkTurningOff("a");
        Assert.False(g.CanDisable("b", displays));
        Assert.False(g.CanDisable("a", displays));
    }

    [Fact]
    public void TurningOffEntryClearsWhenWindowsCatchesUp()
    {
        var g = new LastDisplayGuard();
        g.MarkTurningOff("a");
        g.Prune(new[] { D("a", active: false), D("b") });
        Assert.False(g.IsTurningOff("a"));
    }

    [Fact]
    public void TurningOffEntryExpires()
    {
        var now = DateTime.UtcNow;
        var g = new LastDisplayGuard(() => now);
        g.MarkTurningOff("a");
        now += LastDisplayGuard.Window;
        g.Prune(new[] { D("a"), D("b") });
        Assert.False(g.IsTurningOff("a"));
    }

    [Fact]
    public void UnknownOrInactiveDisplayCannotBeTurnedOff()
    {
        var g = new LastDisplayGuard();
        Assert.False(g.CanDisable("x", new[] { D("a"), D("b") }));
        Assert.False(g.CanDisable("a", new[] { D("a", active: false), D("b"), D("c") }));
    }
}
