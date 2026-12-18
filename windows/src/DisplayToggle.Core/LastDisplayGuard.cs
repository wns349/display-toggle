namespace DisplayToggle.Core;

/// <summary>
/// Never leaves zero displays on. A display that was just turned off counts as off even if
/// Windows still lists it as active for a moment, so two quick shortcuts can't turn off the
/// last two displays.
/// </summary>
public sealed class LastDisplayGuard
{
    private readonly Dictionary<string, DateTime> _turningOff = new();
    private readonly Func<DateTime> _now;
    public static readonly TimeSpan Window = TimeSpan.FromSeconds(5);

    public LastDisplayGuard(Func<DateTime>? now = null) => _now = now ?? (() => DateTime.UtcNow);

    public bool IsTurningOff(string key) => _turningOff.ContainsKey(key);

    /// <summary>Whether <paramref name="key"/> may be turned off now.</summary>
    public bool CanDisable(string key, IReadOnlyCollection<DisplayInfo> displays)
    {
        var target = displays.FirstOrDefault(d => d.Key == key);
        if (target is null || !target.IsActive || IsTurningOff(key)) return false;
        return displays.Any(d => d.IsActive && d.Key != key && !IsTurningOff(d.Key));
    }

    /// <summary>Record that <paramref name="key"/> was just turned off.</summary>
    public void MarkTurningOff(string key) => _turningOff[key] = _now();

    public void MarkOn(string key) => _turningOff.Remove(key);

    /// <summary>Forget entries Windows has caught up with, or that are older than <see cref="Window"/>.</summary>
    public void Prune(IReadOnlyCollection<DisplayInfo> displays)
    {
        var now = _now();
        foreach (var key in _turningOff.Keys.ToList())
        {
            var d = displays.FirstOrDefault(x => x.Key == key);
            if (d is null || !d.IsActive || now - _turningOff[key] >= Window) _turningOff.Remove(key);
        }
    }
}
