// displaytest: checks on a real Windows PC (or a VM with two virtual monitors) that a display can be
// turned off as if unplugged and back on, using the same code as the tray app.
//
//   displaytest list               show the displays Windows sees
//   displaytest test [n] [sec]     turn display n (default: the last non-built-in one) off for sec seconds (default 8), then on
//   displaytest guard              try to turn off every display at once; only one may go off
//   displaytest restore            recovery: put back the layout saved in Windows Settings
//   displaytest selfcheck          check the native struct layouts and that Windows answers (used by CI)
//
// Settings go to a temporary file, so the tray app's settings are not touched.

using System.Runtime.InteropServices;
using DisplayToggle.Core;
using DisplayToggle.Platform;

var store = new SettingsStore(Path.Combine(Path.GetTempPath(), $"displaytest-{Environment.ProcessId}.json"));
store.Load();
var manager = new DisplayManager(store, new WindowsDisplayBackend());
var failures = 0;

Console.WriteLine($"Windows {Environment.OSVersion.Version} ({RuntimeInformation.OSDescription}), {RuntimeInformation.OSArchitecture}");

void Print(string label)
{
    manager.Refresh();
    Console.WriteLine($"--- {label}");
    for (var i = 0; i < manager.Displays.Count; i++)
    {
        var d = manager.Displays[i];
        Console.WriteLine($"  [{i}] {d.Name}  active={d.IsActive}  builtin={d.IsBuiltin}  {(d.IsActive ? d.Resolution : "-")}");
        Console.WriteLine($"      key={d.Key}");
    }
    if (manager.LastError is { } e) Console.WriteLine($"  error: {e}");
}

bool IsActive(string key) { manager.Refresh(); return manager.Displays.Any(d => d.Key == key && d.IsActive); }

void Expect(bool ok, string what)
{
    Console.WriteLine($"{(ok ? "ok  " : "FAIL")} {what}");
    if (!ok) failures++;
}

var cmd = args.Length > 0 ? args[0].ToLowerInvariant() : "list";
try
{
    switch (cmd)
    {
        case "list":
            Print("displays");
            break;

        case "test":
        {
            Print("before");
            DisplayInfo? target = args.Length > 1 && int.TryParse(args[1], out var n) && n >= 0 && n < manager.Displays.Count
                ? manager.Displays[n]
                : manager.Displays.LastOrDefault(d => !d.IsBuiltin && d.IsActive) ?? manager.Displays.Skip(1).FirstOrDefault(d => d.IsActive);
            var seconds = args.Length > 2 && double.TryParse(args[2], out var s) ? s : 8;
            if (target is null || manager.Displays.Count(d => d.IsActive) < 2)
            {
                Console.WriteLine("Need at least two active displays. In VirtualBox: Settings > Display > Monitor Count = 2,");
                Console.WriteLine("install Guest Additions, then turn on the second screen from the VM window's View menu.");
                return 2;
            }
            Console.WriteLine($"Turning off [{manager.Displays.ToList().IndexOf(target)}] {target.Name} for {seconds} s...");
            Expect(manager.SetEnabled(target.Key, false), $"turn off call ({manager.LastError ?? "no error"})");
            Thread.Sleep(2000);
            Print("after turning off");
            Expect(!IsActive(target.Key), "display is off (still connected, no longer active)");
            Thread.Sleep(TimeSpan.FromSeconds(Math.Max(0, seconds - 2)));
            Expect(manager.SetEnabled(target.Key, true), $"turn on call ({manager.LastError ?? "no error"})");
            Thread.Sleep(3000);
            Print("after turning on");
            Expect(IsActive(target.Key), "display is back on");
            break;
        }

        case "guard":
        {
            Print("before");
            var active = manager.Displays.Where(d => d.IsActive).ToList();
            if (active.Count < 2) { Console.WriteLine("Need at least two active displays."); return 2; }
            Console.WriteLine("Turning off every display back to back (as fast shortcuts would)...");
            foreach (var d in active) manager.Toggle(d.Key);
            Thread.Sleep(2000);
            Print("after");
            var stillOn = manager.Displays.Count(d => d.IsActive);
            Expect(stillOn >= 1, $"at least one display stayed on ({stillOn} on)");
            Console.WriteLine("Turning everything back on...");
            manager.RestoreTurnedOff();
            Thread.Sleep(3000);
            Print("after restore");
            Expect(active.All(d => IsActive(d.Key)), "all displays that were on are on again");
            break;
        }

        case "selfcheck":
            foreach (var (name, actual, expected) in DisplayConfig.StructSizes())
                Expect(actual == expected, $"{name} is {actual} bytes (Windows expects {expected})");
            Print("displays");
            Expect(manager.LastError is null, "Windows answered the display query");
            break;

        case "restore":
            DisplayConfig.RestoreSavedLayout();
            Thread.Sleep(2000);
            Print("after restoring the saved layout");
            break;

        default:
            Console.WriteLine("usage: displaytest list | test [n] [seconds] | guard | restore | selfcheck");
            return 1;
    }
}
catch (Exception e)
{
    Console.WriteLine($"FAIL {e.GetType().Name}: {e.Message}");
    failures++;
    try { manager.RestoreTurnedOff(); } catch { }
}
finally
{
    try { File.Delete(store.Path); } catch { }
}

if (cmd is "test" or "guard" or "selfcheck") Console.WriteLine(failures == 0 ? "RESULT: PASS" : $"RESULT: FAIL ({failures})");
return failures == 0 ? 0 : 3;
