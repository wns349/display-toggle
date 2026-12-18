using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

namespace DisplayToggle.UI;

/// <summary>
/// Tray icon matching the app icon: a monitor with a switch, one flat color that suits the taskbar.
/// The knob sits right (filled switch) when every display is on, left (outlined switch) when one is off.
/// </summary>
internal static class Icons
{
    private static readonly Dictionary<(bool on, bool light, int size), Icon> Cache = new();

    public static Icon Tray(bool on, int size)
    {
        var light = Theme.TaskbarIsLight;
        if (Cache.TryGetValue((on, light, size), out var cached)) return cached;
        var color = light ? Color.FromArgb(22, 22, 24) : Color.White;
        using var bmp = new Bitmap(size, size);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            var s = size / 20f; // drawn on a 20×20 grid, like the macOS menu bar icon
            g.ScaleTransform(s, s);
            using var pen = new Pen(color, 1.5f);
            using var brush = new SolidBrush(color);
            DrawRounded(g, pen, null, new RectangleF(1.75f, 2.75f, 16.5f, 10.5f), 2f);
            g.FillRectangle(brush, 9.25f, 13.5f, 1.5f, 2f);
            DrawRounded(g, null, brush, new RectangleF(6.5f, 15f, 7f, 1.5f), 0.75f);
            var pill = new RectangleF(5.5f, 5.75f, 9f, 4.5f);
            const float d = 3f;
            if (on)
            {
                using var path = Rounded(pill, 2.25f);
                path.AddEllipse(pill.Right - d - 0.75f, pill.Top + 0.75f, d, d);
                path.FillMode = FillMode.Alternate;
                g.FillPath(brush, path);
            }
            else
            {
                using var thin = new Pen(color, 1f);
                var inner = pill; inner.Inflate(-0.5f, -0.5f);
                DrawRounded(g, thin, null, inner, 1.75f);
                g.FillEllipse(brush, pill.Left + 0.75f, pill.Top + 0.75f, d, d);
            }
        }
        var handle = bmp.GetHicon();
        var icon = (Icon)Icon.FromHandle(handle).Clone();
        DestroyIcon(handle);
        Cache[(on, light, size)] = icon;
        return icon;
    }

    /// <summary>The app icon embedded in the .exe (white tile, black monitor and switch).</summary>
    public static Icon App
    {
        get
        {
            using var stream = typeof(Icons).Assembly.GetManifestResourceStream("app.ico");
            return stream is null ? SystemIcons.Application : new Icon(stream);
        }
    }

    public static GraphicsPath Rounded(RectangleF r, float radius)
    {
        var path = new GraphicsPath();
        var d = radius * 2;
        if (d <= 0) { path.AddRectangle(r); return path; }
        path.AddArc(r.X, r.Y, d, d, 180, 90);
        path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    public static void DrawRounded(Graphics g, Pen? pen, Brush? brush, RectangleF r, float radius)
    {
        using var path = Rounded(r, radius);
        if (brush is not null) g.FillPath(brush, path);
        if (pen is not null) g.DrawPath(pen, path);
    }

    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr hIcon);
}
