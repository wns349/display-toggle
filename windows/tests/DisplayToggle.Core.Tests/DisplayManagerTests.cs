using DisplayToggle.Core;

/// <summary>A pretend set of monitors. Optionally lags: a turned-off display stays listed as active once.</summary>
public sealed class FakeBackend : IDisplayBackend
{
    public readonly Dictionary<string, DisplayTarget> Targets = new();
    public readonly List<string> Calls = new();
    public bool FailEnable;
    public bool FailDisable;
    public bool FailList;
    public bool FailRestore;
    public int Lag; // List() calls that still report a turned-off display as active

    private readonly Dictionary<string, int> _lagging = new();

    public FakeBackend(params (string key, bool builtin, bool active)[] displays)
    {
        foreach (var (key, builtin, active) in displays)
            Targets[key] = new DisplayTarget(key, key.ToUpperInvariant(), builtin, active, 1920, 1080);
    }

    public List<DisplayTarget> List()
    {
        if (FailList) throw new InvalidOperationException("no answer");
        var r = Targets.Values.Select(t =>
            _lagging.TryGetValue(t.Key, out var n) && n > 0 ? t with { IsActive = true } : t).ToList();
        foreach (var k in _lagging.Keys.ToList()) _lagging[k]--;
        return r;
    }

    public void Disable(string key)
    {
        Calls.Add("off " + key);
        if (FailDisable) throw new InvalidOperationException("driver said no");
        Targets[key] = Targets[key] with { IsActive = false };
        if (Lag > 0) _lagging[key] = Lag;
    }

    public void Enable(string key)
    {
        Calls.Add("on " + key);
        if (FailEnable) throw new InvalidOperationException("driver said no");
        if (_lagging.GetValueOrDefault(key) > 0) return; // still listed as on: the real one does nothing then
        Targets[key] = Targets[key] with { IsActive = true };
    }

    public void RestoreSavedLayout()
    {
        Calls.Add("restore");
        if (FailRestore) throw new InvalidOperationException("driver said no");
        foreach (var k in Targets.Keys.ToList()) Targets[k] = Targets[k] with { IsActive = true };
    }
}

public class DisplayManagerTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "dt-mgr-" + Guid.NewGuid());
    private SettingsStore NewStore() { var s = new SettingsStore(Path.Combine(_dir, "settings.json")); s.Load(); return s; }
    public void Dispose() { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); }

    private (DisplayManager, FakeBackend, SettingsStore) Make(params (string, bool, bool)[] displays)
    {
        var b = new FakeBackend(displays);
        var store = NewStore();
        var m = new DisplayManager(store, b);
        m.Refresh();
        return (m, b, store);
    }

    [Fact]
    public void ListsBuiltinFirstThenByName()
    {
        var (m, _, _) = Make(("zebra", false, true), ("laptop", true, true), ("alpha", false, true));
        Assert.Equal(new[] { "laptop", "alpha", "zebra" }, m.Displays.Select(d => d.Key));
    }

    [Fact]
    public void TurnsOffAndOn()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        Assert.True(m.SetEnabled("dell", false));
        Assert.False(m.Displays.Single(d => d.Key == "dell").IsActive);
        Assert.True(m.HasDisabled);
        Assert.True(m.SetEnabled("dell", true));
        Assert.Equal(new[] { "off dell", "on dell" }, b.Calls);
    }

    [Fact]
    public void RefusesLastDisplay()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        m.SetEnabled("dell", false);
        Assert.False(m.SetEnabled("laptop", false));
        Assert.Contains("no active display", m.LastError);
        Assert.DoesNotContain("off laptop", b.Calls);
    }

    [Fact]
    public void TwoQuickTogglesNeverTurnOffBoth()
    {
        // Windows keeps listing "dell" as active for a moment after it was turned off.
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        b.Lag = 3;
        m.Toggle("dell");
        m.Toggle("laptop");
        Assert.Equal(new[] { "off dell" }, b.Calls);
        Assert.True(b.Targets["laptop"].IsActive);
    }

    [Fact]
    public void RemembersTurnedOffUntilBackOn()
    {
        var (m, _, store) = Make(("laptop", true, true), ("dell", false, true));
        m.SetEnabled("dell", false);
        Assert.Equal(new[] { "dell" }, NewStoreFrom(store).TurnedOff);
        m.SetEnabled("dell", true);
        Assert.Empty(NewStoreFrom(store).TurnedOff);
    }

    private static AppSettings NewStoreFrom(SettingsStore s) => new SettingsStore(s.Path).Load();

    [Fact]
    public void RestoreAfterCrashTurnsBackOnlyWhatThisAppTurnedOff()
    {
        // "tv" was turned off in Windows Settings by the user; "dell" by this app before a crash.
        var b = new FakeBackend(("laptop", true, true), ("dell", false, false), ("tv", false, false));
        var store = NewStore();
        store.Settings.TurnedOff.Add("dell");
        store.Save();
        var m = new DisplayManager(store, b);
        m.RestoreTurnedOff();
        Assert.True(b.Targets["dell"].IsActive);
        Assert.False(b.Targets["tv"].IsActive);
        Assert.Empty(new SettingsStore(store.Path).Load().TurnedOff);
    }

    [Fact]
    public void RestoreFallsBackToSavedLayoutWhenEnableFails()
    {
        var b = new FakeBackend(("laptop", true, true), ("dell", false, false)) { FailEnable = true };
        var store = NewStore();
        store.Settings.TurnedOff.Add("dell");
        var m = new DisplayManager(store, b);
        m.RestoreTurnedOff();
        Assert.Contains("restore", b.Calls);
        Assert.True(b.Targets["dell"].IsActive);
    }

    [Fact]
    public void TurnAllOnEnablesEveryDisplay()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, false), ("tv", false, false));
        m.EnableAll();
        Assert.False(m.HasDisabled);
        Assert.DoesNotContain("restore", b.Calls);
    }

    [Fact]
    public void FailedDisableIsReportedAndForgotten()
    {
        var (m, b, store) = Make(("laptop", true, true), ("dell", false, true));
        b.FailDisable = true;
        Assert.False(m.SetEnabled("dell", false));
        Assert.Equal("driver said no", m.LastError);
        Assert.Empty(NewStoreFrom(store).TurnedOff);
        Assert.True(m.CanDisable(m.Displays.Single(d => d.Key == "dell")));
    }

    [Fact]
    public void DisplayBackByItselfIsDroppedFromTurnedOff()
    {
        var (m, b, store) = Make(("laptop", true, true), ("dell", false, true));
        m.SetEnabled("dell", false);
        b.Targets["dell"] = b.Targets["dell"] with { IsActive = true }; // replugged
        m.Refresh();
        Assert.Empty(NewStoreFrom(store).TurnedOff);
    }

    [Fact]
    public void NicknamesAreCleanedAndUsed()
    {
        var (m, _, _) = Make(("laptop", true, true), ("dell", false, true));
        m.SetNickname("dell", "  Left Dell  ");
        Assert.Equal("Left Dell", m.Displays.Single(d => d.Key == "dell").DisplayName);
        Assert.Equal("Left Dell", m.NameFor("dell"));
        m.SetNickname("dell", "");
        Assert.Equal("DELL", m.NameFor("dell"));
    }

    [Fact]
    public void UnpluggedDisplaysStayListedUntilForgotten()
    {
        var (m, b, store) = Make(("laptop", true, true), ("dell", false, true));
        store.Settings.Shortcuts["dell"] = new Shortcut('D', Mods.Ctrl | Mods.Alt, "D");
        m.SetNickname("dell", "Left");
        b.Targets.Remove("dell");
        m.Refresh();
        Assert.Equal(new[] { "dell" }, m.UnpluggedKeys());
        Assert.Equal("Left", m.NameFor("dell"));
        Assert.Equal("DELL", m.KnownName("dell"));
        m.Forget("dell");
        Assert.Empty(m.UnpluggedKeys());
        var saved = NewStoreFrom(store);
        Assert.False(saved.Shortcuts.ContainsKey("dell"));
        Assert.False(saved.Nicknames.ContainsKey("dell"));
    }

    [Fact]
    public void BuiltinIsNotRememberedAsUnplugged()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        b.Targets.Remove("laptop");
        m.Refresh();
        Assert.Empty(m.UnpluggedKeys());
    }

    [Fact]
    public void TurnedOffIsRememberedWhileWindowsStillListsItAsOn()
    {
        var (m, b, store) = Make(("laptop", true, true), ("dell", false, true));
        b.Lag = 2;
        m.SetEnabled("dell", false);
        Assert.Equal(new[] { "dell" }, NewStoreFrom(store).TurnedOff);
        b.Lag = 0;
        Assert.True(m.RestoreTurnedOff()); // quitting right away: it still looks active
        Assert.True(b.Targets["dell"].IsActive);
        Assert.Contains("on dell", b.Calls);
    }

    [Fact]
    public void FailedReadAtLaunchKeepsTheRestoreList()
    {
        var b = new FakeBackend(("laptop", true, true), ("dell", false, false)) { FailList = true };
        var store = NewStore();
        store.Settings.TurnedOff.Add("dell");
        store.Save();
        var m = new DisplayManager(store, b);
        Assert.False(m.RestoreTurnedOff());
        Assert.Equal(new[] { "dell" }, NewStoreFrom(store).TurnedOff);
        b.FailList = false;
        Assert.True(m.RestoreTurnedOff());
        Assert.True(b.Targets["dell"].IsActive);
        Assert.Null(m.LastError);
    }

    [Fact]
    public void RefusedRestoreIsReportedAndKept()
    {
        var b = new FakeBackend(("laptop", true, true), ("dell", false, false), ("tv", false, false)) { FailEnable = true, FailRestore = true };
        var store = NewStore();
        store.Settings.TurnedOff.AddRange(new[] { "dell", "tv" });
        var m = new DisplayManager(store, b);
        Assert.False(m.RestoreTurnedOff());
        Assert.Equal(new[] { "dell", "tv" }, NewStoreFrom(store).TurnedOff);
        b.FailEnable = false;
        Assert.True(m.RestoreTurnedOff(new[] { "dell" })); // a retry for one leaves the other alone
        Assert.True(b.Targets["dell"].IsActive);
        Assert.False(b.Targets["tv"].IsActive);
    }

    [Fact]
    public void RestoringAgainAfterACancelledShutdownWorks()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        m.SetEnabled("dell", false);
        m.RestoreTurnedOff();
        m.SetEnabled("dell", false);
        m.RestoreTurnedOff();
        Assert.True(b.Targets["dell"].IsActive);
    }

    [Fact]
    public void ErrorsDoNotLinger()
    {
        var (m, b, _) = Make(("laptop", true, true), ("dell", false, true));
        b.FailList = true;
        m.Refresh();
        Assert.NotNull(m.LastError);
        b.FailList = false;
        m.Refresh();
        Assert.Null(m.LastError);
        b.FailDisable = true;
        m.SetEnabled("dell", false);
        m.Refresh();
        Assert.Equal("driver said no", m.LastError); // still shown after the refresh that follows a change
        m.ClearError();
        Assert.Null(m.LastError);
    }

    [Fact]
    public void ListErrorIsReportedNotThrown()
    {
        var store = NewStore();
        var m = new DisplayManager(store, new ThrowingBackend());
        m.Refresh();
        Assert.Equal("boom", m.LastError);
        Assert.Empty(m.Displays);
    }

    private sealed class ThrowingBackend : IDisplayBackend
    {
        public List<DisplayTarget> List() => throw new InvalidOperationException("boom");
        public void Disable(string key) { }
        public void Enable(string key) { }
        public void RestoreSavedLayout() { }
    }
}
