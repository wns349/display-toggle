namespace DisplayToggle;

/// <summary>Writes unexpected errors next to settings.json so they can be reported, and keeps the app running.</summary>
internal static class ErrorLog
{
    private const long MaxBytes = 256 * 1024;

    public static void Write(Exception ex)
    {
        try
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "DisplayToggle");
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "errors.log");
            if (File.Exists(path) && new FileInfo(path).Length > MaxBytes) File.Delete(path);
            File.AppendAllText(path, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss}  v{Application.ProductVersion}{Environment.NewLine}{ex}{Environment.NewLine}{Environment.NewLine}");
        }
        catch { /* logging must never throw */ }
    }
}
