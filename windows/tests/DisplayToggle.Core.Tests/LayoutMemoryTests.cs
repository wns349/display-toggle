using DisplayToggle.Core;

public class LayoutMemoryTests
{
    private readonly LayoutMemory<string> _m = new();

    [Fact]
    public void OneDisplayOffAndOn()
    {
        _m.BeforeOff(new[] { "a", "b" }, "a0b1", "full");
        _m.Changed(new[] { "b" }, "b0"); // Windows moved b into a's place
        Assert.Equal("full", _m.For(new[] { "a", "b" }, "b0"));
        _m.Changed(new[] { "a", "b" }, "a0b1");
        Assert.Null(_m.For(new[] { "a", "b" }, "a0b1"));
    }

    [Theory]
    [InlineData("a", "b")]
    [InlineData("b", "a")]
    public void SeveralOffComeBackInAnyOrder(string first, string second)
    {
        _m.BeforeOff(new[] { "a", "b", "c" }, "abc", "full");
        _m.Changed(new[] { "b", "c" }, "bc");
        _m.BeforeOff(new[] { "b", "c" }, "bc", "partial");
        _m.Changed(new[] { "c" }, "c");
        Assert.Equal("full", _m.For(new[] { first, "c" }, "c"));
        _m.Changed(new[] { first, "c" }, "two");
        Assert.Equal("full", _m.For(new[] { first, second, "c" }, "two"));
    }

    [Fact]
    public void NotUsedAfterTheUserRearranged()
    {
        _m.BeforeOff(new[] { "a", "b", "c" }, "abc", "full");
        _m.Changed(new[] { "b", "c" }, "bc");
        Assert.Null(_m.For(new[] { "a", "b", "c" }, "cb"));
        _m.BeforeOff(new[] { "b", "c" }, "cb", "newer");
        _m.Changed(new[] { "c" }, "c");
        Assert.Equal("newer", _m.For(new[] { "b", "c" }, "c"));
        Assert.Null(_m.For(new[] { "a", "c" }, "c"));
    }
}
