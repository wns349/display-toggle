using DisplayToggle.Core;

public class NicknameAndSettingsTests
{
    [Fact] public void TrimsSpaces() => Assert.Equal("Left Dell", Nicknames.Clean("  Left Dell  "));
    [Fact] public void EmptyRemoves() => Assert.Null(Nicknames.Clean("   "));
    [Fact] public void CutsAt24() => Assert.Equal(new string('a', 24), Nicknames.Clean(new string('a', 30)));

    [Fact]
    public void EmojiCountsAsOne()
    {
        var s = string.Concat(Enumerable.Repeat("👍🏽", 30)); // skin-tone emoji: several UTF-16 units each
        var clean = Nicknames.Clean(s)!;
        Assert.Equal(24, Nicknames.Length(clean));
        Assert.StartsWith("👍🏽", clean);
    }

    [Fact]
    public void SubtitleShowsModelWhenNicknamed()
    {
        var d = new DisplayInfo { Key = "k", Name = "DELL S2725QC", Nickname = "Left", IsActive = true, Width = 2560, Height = 1440 };
        Assert.Equal("Left", d.DisplayName);
        Assert.Equal("DELL S2725QC · On · 2560×1440", d.SettingsStatus);
        Assert.Equal("On · 2560×1440", (d with { Nickname = null }).SettingsStatus);
        Assert.Equal("Off", (d with { Nickname = null, IsActive = false }).PanelSubtitle);
    }

    [Fact]
    public void BuiltinIsMarked() =>
        Assert.Equal("Generic PnP (built-in)", new DisplayInfo { Key = "k", Name = "Generic PnP", IsBuiltin = true }.ModelName);

    [Fact]
    public void SettingsRoundTripAndCleanOnLoad()
    {
        var dir = Path.Combine(Path.GetTempPath(), "dt-test-" + Guid.NewGuid());
        var path = Path.Combine(dir, "settings.json");
        var store = new SettingsStore(path);
        store.Load();
        store.Settings.Shortcuts["dell"] = new Shortcut('D', Mods.Ctrl | Mods.Alt, "D");
        store.Settings.Nicknames["dell"] = new string('x', 40);
        store.Settings.TurnedOff.Add("dell");
        store.Save();

        var again = new SettingsStore(path).Load();
        Assert.Equal("Ctrl+Alt+D", again.Shortcuts["dell"].Text);
        Assert.Equal(24, again.Nicknames["dell"].Length);
        Assert.Equal(new[] { "dell" }, again.TurnedOff);
        Directory.Delete(dir, true);
    }

    [Fact]
    public void BrokenFileGivesDefaults()
    {
        var path = Path.GetTempFileName();
        File.WriteAllText(path, "{ not json");
        var s = new SettingsStore(path).Load();
        Assert.Empty(s.Shortcuts);
        File.Delete(path);
    }

    [Fact]
    public void LockedFileIsReadLaterAndNotReplaced()
    {
        var dir = Path.Combine(Path.GetTempPath(), "dt-lock-" + Guid.NewGuid());
        var path = Path.Combine(dir, "settings.json");
        var good = new SettingsStore(path);
        good.Settings.Nicknames["dell"] = "Left";
        good.Settings.Nicknames["tv"] = "Old";
        good.Save();

        using (new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
        {
            var store = new SettingsStore(path);
            store.Load();
            Assert.Empty(store.Settings.Nicknames);
            store.Settings.Nicknames["tv"] = "New";
            store.Save();
            Assert.False(store.RetryLoad());
            _late = store;
        }
        Assert.True(_late!.RetryLoad());
        Assert.Equal("Left", _late.Settings.Nicknames["dell"]);
        Assert.Equal("New", _late.Settings.Nicknames["tv"]);
        _late.Save();
        Assert.Equal("New", new SettingsStore(path).Load().Nicknames["tv"]);
        Directory.Delete(dir, true);
    }

    private SettingsStore? _late;

    [Fact]
    public void BrokenFileIsKeptWhenSaving()
    {
        var path = Path.GetTempFileName();
        File.WriteAllText(path, "{ not json");
        var store = new SettingsStore(path);
        store.Load();
        store.Save();
        store.Save(); // only the first save moves it
        Assert.Equal("{ not json", File.ReadAllText(store.UnreadablePath));
        Assert.Empty(new SettingsStore(path).Load().Shortcuts);
        File.Delete(path);
        File.Delete(store.UnreadablePath);
    }
}

public class DisplayNamesTests
{
    private const string Uid0 = @"\\?\display#default_monitor#4&17f0ff54&0&uid0#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}";
    private const string Uid1 = @"\\?\display#default_monitor#4&17f0ff54&0&uid1#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}";

    [Fact] public void NumberedFromDevicePath() => Assert.Equal("Display 2", DisplayNames.Fallback(Uid1, 7));

    [Fact]
    public void SameNameWhateverTheOrder()
    {
        // Names used to come from list position and swapped when a display went off (seen in VirtualBox).
        Assert.Equal("Display 1", DisplayNames.Fallback(Uid0, 5));
        Assert.Equal("Display 2", DisplayNames.Fallback(Uid1, 3));
    }

    [Fact] public void LargeUidUsesTargetId() => Assert.Equal("Display 5", DisplayNames.Fallback(@"\\?\display#dell#5&1&uid4353#{x}", 4));
    [Fact] public void NoDevicePathUsesTargetId() => Assert.Equal("Display 1", DisplayNames.Fallback("target:0000:0", 0));
}
