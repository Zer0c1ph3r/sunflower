# ---------------------------------------------------------------------------
#  SUNFLOWER.EXE  //  terminal edition, hacker vibe
#  Matrix rain + ASCII sunflower that "compiles" itself into existence.
#
#  Runs natively on Windows 10/11 (Windows PowerShell 5.1 or PowerShell 7+).
#  Best in Windows Terminal or a normal console window (NOT PowerShell ISE).
#
#  One-liner:
#    irm https://raw.githubusercontent.com/Zer0c1ph3r/sunflower/main/sunflower.ps1 | iex
#
#  Or locally:
#    powershell -ExecutionPolicy Bypass -File sunflower.ps1
#
#  Keys:  R / Space = replant      Q / Esc / Ctrl+C = quit
# ---------------------------------------------------------------------------

$sunflowerSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class MatrixSunflower
{
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int n);
    [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint mode);

    const string ESC = "\u001b[";
    const string Glyphs = "01ABCDEF23456789<>/\\|{}[]=+*#$%&@!?:;~^";
    const int SeedCount = 230;
    const double Golden = 2.399963229728653;

    // ------------------------------------------------------------ state
    static int W, H, GH, gy;
    static char[] ch;
    static int[] col;
    static int[] colLen;
    static double[] colSpeed, colOff;
    static double t, dt, wind;
    static double headX, headY, headR, headScale;
    static int seedsShown;
    static bool beeOn;
    static volatile bool quit;
    static ConsoleCancelEventHandler onCancel;
    static readonly Random rng = new Random(1337);
    static readonly List<double[]> pollen = new List<double[]>();
    static double spawnAcc;

    static readonly double[,] leafData = new double[,] {
        // u (along stem), dir (-1 left / +1 right), angle deg, length (x gy), phase
        { 0.26, -1.0, 28.0, 0.28, 0.0 },
        { 0.44,  1.0, 34.0, 0.25, 1.7 },
        { 0.62, -1.0, 40.0, 0.18, 3.1 }
    };

    static readonly double[] bootAt = { 0.0, 0.9, 1.5, 2.1, 2.8, 3.6, 4.6, 6.5 };
    static readonly string[] bootText = {
        "root@bloom:~# ./sunflower.exe --grow --no-sandbox",
        "[ OK ] mounting /dev/soil",
        "[ OK ] injecting seed payload",
        "[ .. ] bypassing winter firewall",
        "[ OK ] photosynthesis daemon online",
        "[ OK ] stem.grow() -> 100%",
        "[ >> ] decrypting petals ...",
        "[WARN] bee.exe detected on port 8080"
    };

    // ------------------------------------------------------------ helpers
    static int Cl(int v) { return v < 0 ? 0 : (v > 255 ? 255 : v); }
    static double Clamp01(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
    static double Ease(double x) { x = Clamp01(x); return x * x * (3.0 - 2.0 * x); }
    static double EaseOut(double x) { x = Clamp01(x); double v = 1.0 - x; return 1.0 - v * v * v; }
    static double Lerp(double a, double b, double u) { return a + (b - a) * u; }

    static uint Hash(int a, int b, int c)
    {
        uint h = (uint)a * 374761393u + (uint)b * 668265263u + (uint)c * 2246822519u + 1013904223u;
        h ^= h >> 13; h *= 1274126177u; h ^= h >> 16;
        return h;
    }

    static char Glyph(int x, int y, int s) { return Glyphs[(int)(Hash(x, y, s) % (uint)Glyphs.Length)]; }

    static double[] Bez(double[] a, double[] b, double[] c, double[] d, double u)
    {
        double v = 1.0 - u;
        return new double[] {
            v * v * v * a[0] + 3 * v * v * u * b[0] + 3 * v * u * u * c[0] + u * u * u * d[0],
            v * v * v * a[1] + 3 * v * v * u * b[1] + 3 * v * u * u * c[1] + u * u * u * d[1] };
    }

    static void Put(int x, int y, char c, int r, int g, int b)
    {
        if (x < 0 || y < 0 || x >= W || y >= GH) return;
        int i = y * W + x;
        ch[i] = c;
        col[i] = (Cl(r) << 16) | (Cl(g) << 8) | Cl(b);
    }

    static void Resize(int w, int h)
    {
        W = Math.Max(20, w); H = Math.Max(12, h);
        GH = H - 1;
        gy = Math.Max(8, GH - 4);
        ch = new char[W * GH];
        col = new int[W * GH];
        colLen = new int[W];
        colSpeed = new double[W];
        colOff = new double[W];
        for (int x = 0; x < W; x++)
        {
            colLen[x] = 6 + rng.Next(16);
            colSpeed[x] = 5.0 + rng.NextDouble() * 14.0;
            colOff[x] = rng.NextDouble() * (GH + colLen[x]);
        }
    }

    // ------------------------------------------------------------ entry point
    public static void Run()
    {
        // reset state so the animation can be launched repeatedly in one session
        quit = false;
        pollen.Clear();
        spawnAcc = 0;
        beeOn = false;
        seedsShown = 0;

        IntPtr hOut = GetStdHandle(-11);
        uint oldMode = 0;
        bool haveMode = GetConsoleMode(hOut, out oldMode);
        if (haveMode) SetConsoleMode(hOut, oldMode | 0x0004);   // ENABLE_VIRTUAL_TERMINAL_PROCESSING

        Stream o = Console.OpenStandardOutput();

        // Handler is stored so it can be removed on exit; otherwise Ctrl+C would
        // stay hijacked in the user's PowerShell session after the animation ends.
        onCancel = delegate(object s, ConsoleCancelEventArgs e) { e.Cancel = true; quit = true; };
        Console.CancelKeyPress += onCancel;

        string oldTitle = null;
        try { oldTitle = Console.Title; } catch (Exception) { }
        try { Console.Title = "root@bloom: ~/sunflower.exe"; } catch (Exception) { }

        Emit(o, ESC + "?1049h" + ESC + "?25l" + ESC + "?7l" + ESC + "48;2;0;0;0m" + ESC + "2J");

        Stopwatch life = Stopwatch.StartNew();
        Stopwatch real = Stopwatch.StartNew();
        Stopwatch frame = new Stopwatch();
        double last = 0;
        StringBuilder sb = new StringBuilder(1 << 16);
        int lw = -1, lh = -1;

        try
        {
            while (!quit)
            {
                frame.Restart();
                try
                {
                    while (Console.KeyAvailable)
                    {
                        ConsoleKeyInfo k = Console.ReadKey(true);
                        if (k.Key == ConsoleKey.Escape || k.Key == ConsoleKey.Q) quit = true;
                        else if (k.Key == ConsoleKey.R || k.Key == ConsoleKey.Spacebar)
                        {
                            life.Restart();
                            pollen.Clear();
                        }
                    }
                }
                catch (InvalidOperationException) { }

                int w = Console.WindowWidth, h = Console.WindowHeight;
                if (w != lw || h != lh)
                {
                    Resize(w, h);
                    lw = w; lh = h;
                    Emit(o, ESC + "48;2;0;0;0m" + ESC + "2J");
                }

                double now = real.Elapsed.TotalSeconds;
                dt = Math.Min(0.1, now - last);
                last = now;
                t = life.Elapsed.TotalSeconds;

                Render();
                BuildOutput(sb);
                Emit(o, sb.ToString());

                int wait = 33 - (int)frame.ElapsedMilliseconds;
                if (wait > 1) Thread.Sleep(wait);
            }
        }
        finally
        {
            Emit(o, ESC + "0m" + ESC + "?7h" + ESC + "?25h" + ESC + "?1049l");
            if (haveMode) SetConsoleMode(hOut, oldMode);
            Console.CancelKeyPress -= onCancel;
            if (oldTitle != null) { try { Console.Title = oldTitle; } catch (Exception) { } }
        }
    }

    static void Emit(Stream o, string s)
    {
        byte[] b = Encoding.ASCII.GetBytes(s);
        o.Write(b, 0, b.Length);
        o.Flush();
    }

    // ------------------------------------------------------------ frame -> escape codes
    static void BuildOutput(StringBuilder sb)
    {
        sb.Length = 0;
        double scanY = (t * 7.0) % GH;
        int prev = -1;
        for (int y = 0; y < GH; y++)
        {
            double m = 1.0 + 0.45 * Math.Max(0.0, 1.0 - Math.Abs(y - scanY) / 2.5);
            sb.Append(ESC).Append(y + 1).Append(";1H");
            int row = y * W;
            for (int x = 0; x < W; x++)
            {
                char c = ch[row + x];
                if (c == ' ') { sb.Append(' '); continue; }
                int v = col[row + x];
                int r = Math.Min(255, (int)(((v >> 16) & 255) * m)) & 0xF0;
                int g = Math.Min(255, (int)(((v >> 8) & 255) * m)) & 0xF0;
                int b = Math.Min(255, (int)((v & 255) * m)) & 0xF0;
                int q = (r << 16) | (g << 8) | b;
                if (q != prev)
                {
                    sb.Append(ESC).Append("38;2;").Append(r).Append(';').Append(g).Append(';').Append(b).Append('m');
                    prev = q;
                }
                sb.Append(c);
            }
        }

        // status bar (inverse green)
        double bloomPct = Ease((t - 4.0) / 4.0) * 100.0;
        string st = " SUNFLOWER.EXE | bloom:" + ((int)bloomPct).ToString("000", CultureInfo.InvariantCulture) + "%"
                  + " | seeds:" + seedsShown + "/" + SeedCount
                  + " | wind:" + wind.ToString("+0.00;-0.00", CultureInfo.InvariantCulture)
                  + " | bee:" + (beeOn ? "ONLINE" : "------")
                  + " | [R]eplant [Q]uit";
        if (st.Length > W - 1) st = st.Substring(0, W - 1);
        st = st.PadRight(W - 1);
        sb.Append(ESC).Append(H).Append(";1H");
        sb.Append(ESC).Append("48;2;0;230;70m").Append(ESC).Append("38;2;0;0;0m").Append(st);
        sb.Append(ESC).Append("48;2;0;0;0m");
    }

    // ------------------------------------------------------------ scene
    static void Render()
    {
        Array.Clear(col, 0, col.Length);
        for (int i = 0; i < ch.Length; i++) ch[i] = ' ';
        wind = Math.Sin(t * 0.7) * 0.6 + Math.Sin(t * 1.9 + 1.0) * 0.25 + Math.Sin(t * 0.23) * 0.15;

        DrawRain();
        DrawGround();
        DrawBoot();
        DrawFlower();
        DrawBee();
        DrawPollen();
        DrawGrass();
        DrawBanner();
        Glitch();
    }

    static void DrawRain()
    {
        for (int x = 0; x < W; x++)
        {
            double len = colLen[x];
            double cyc = GH + len + 4.0;
            double pos = (colOff[x] + t * colSpeed[x]) % cyc;
            int y0 = Math.Max(0, (int)Math.Floor(pos - len));
            int y1 = Math.Min(GH - 1, (int)Math.Floor(pos));
            for (int y = y0; y <= y1; y++)
            {
                double d = pos - y;
                if (d < 0 || d >= len) continue;
                if (d < 1.0)
                    Put(x, y, Glyph(x, y, (int)(t * 30.0)), 200, 255, 215);
                else
                {
                    double k = 1.0 - d / len;
                    Put(x, y, Glyph(x, y, (int)(t * 3.0) + x), 0, (int)(28 + 150 * k * k), (int)(6 + 34 * k));
                }
            }
        }
    }

    static void DrawGround()
    {
        for (int y = gy; y < GH; y++)
        {
            for (int x = 0; x < W; x++)
            {
                if (y == gy)
                    Put(x, y, (Hash(x, 5, 5) % 7u) == 0 ? '#' : '=', 40, 175, 85);
                else
                {
                    double f = 1.0 - (double)(y - gy) / (GH - gy + 1) * 0.65;
                    char c = (Hash(x, y, (int)(t * 0.7)) & 1u) == 0 ? '0' : '1';
                    Put(x, y, c, (int)(20 * f), (int)(105 * f), (int)(45 * f));
                }
            }
        }
    }

    static void DrawBoot()
    {
        double fade = t > 12.0 ? 0.45 : 1.0;
        for (int i = 0; i < bootText.Length; i++)
        {
            double el = t - bootAt[i];
            if (el < 0) break;
            string s = bootText[i];
            int n = Math.Min(s.Length, (int)(el * 55.0));
            int r = 200, g = 255, b = 200;
            if (s.StartsWith("[ OK ]", StringComparison.Ordinal)) { r = 80; g = 255; b = 120; }
            else if (s.StartsWith("[ .. ]", StringComparison.Ordinal)) { r = 255; g = 220; b = 80; }
            else if (s.StartsWith("[ >> ]", StringComparison.Ordinal)) { r = 90; g = 220; b = 255; }
            else if (s.StartsWith("[WARN]", StringComparison.Ordinal)) { r = 255; g = 160; b = 40; }
            r = (int)(r * fade); g = (int)(g * fade); b = (int)(b * fade);
            for (int k = 0; k < n; k++) Put(2 + k, 1 + i, s[k], r, g, b);
            if (n < s.Length && ((int)(t * 8.0) & 1) == 0) Put(2 + n, 1 + i, '_', r, g, b);
        }
    }

    static void DrawFlower()
    {
        double cx = W / 2.0;
        double rr = Math.Max(3.0, Math.Min(gy * 0.30, W * 0.17));
        double stemRows = Math.Max(5.0, gy - rr * 1.3 - 3.0);
        double grow = EaseOut(Clamp01(t / 4.0));
        double Hs = stemRows * grow;
        double topDx = (-3.0 + wind * 5.0) * grow;

        double[] p0 = { cx, gy };
        double[] p1 = { cx + topDx * 0.05, gy - Hs * 0.40 };
        double[] p2 = { cx + topDx * 0.45, gy - Hs * 0.80 };
        double[] p3 = { cx + topDx, gy - Hs };

        // ---- stem
        if (Hs > 0.5)
        {
            int steps = (int)(Hs * 3.0) + 2;
            for (int i = 0; i <= steps; i++)
            {
                double u = i / (double)steps;
                double[] p = Bez(p0, p1, p2, p3, u);
                double[] a = Bez(p0, p1, p2, p3, Math.Max(0.0, u - 0.02));
                double[] b = Bez(p0, p1, p2, p3, Math.Min(1.0, u + 0.02));
                double vx = (b[0] - a[0]) / 2.0, vy = b[1] - a[1];
                double slope = Math.Abs(vy) < 1e-6 ? 0.0 : vx / (-vy);
                char c = slope > 0.45 ? '/' : (slope < -0.45 ? '\\' : '|');
                int x = (int)Math.Round(p[0]), y = (int)Math.Round(p[1]);
                Put(x, y, c, 70, 215, 90);
                Put(x + 1, y, c, 28, 125, 52);
            }
        }

        // ---- leaves (sprout as the stem passes them)
        for (int li = 0; li < leafData.GetLength(0); li++)
        {
            double U = leafData[li, 0], dir = leafData[li, 1], ang = leafData[li, 2];
            double lenFrac = leafData[li, 3], ph = leafData[li, 4];
            double ls = Ease(Clamp01((grow - U) / 0.3));
            if (ls <= 0.02) continue;
            double uc = Math.Min(1.0, U / Math.Max(grow, 0.001));
            double[] bp = Bez(p0, p1, p2, p3, uc);
            double a = (ang + Math.Sin(t * 1.8 + ph) * 5.0 + wind * 8.0) * Math.PI / 180.0;
            double dxr = dir * Math.Cos(a), dyr = -Math.Sin(a);
            double L = lenFrac * gy * ls;
            double Wd = Math.Max(0.8, 0.3 * L);
            int bx0 = (int)(bp[0] - 2 * L - 3), bx1 = (int)(bp[0] + 2 * L + 3);
            int by0 = (int)(bp[1] - L - 3), by1 = (int)(bp[1] + L + 3);
            for (int y = by0; y <= by1; y++)
                for (int x = bx0; x <= bx1; x++)
                {
                    double vx = (x - bp[0]) / 2.0, vy = y - bp[1];
                    double lx = vx * dxr + vy * dyr;
                    double ly = -vx * dyr + vy * dxr;
                    if (lx < 0 || lx > L) continue;
                    double wid = Wd * Math.Pow(Math.Sin(Math.PI * lx / L), 0.8) + 0.3;
                    if (Math.Abs(ly) > wid) continue;
                    double k = lx / L;
                    int r = (int)Lerp(15, 80, k), g = (int)Lerp(95, 225, k), b = (int)Lerp(35, 110, k);
                    if (Math.Abs(ly) < 0.5) Put(x, y, '=', 150, 255, 170);
                    else if (Math.Abs(ly) > wid * 0.78) Put(x, y, '%', r, g, b);
                    else Put(x, y, (Hash(x, y, 1) & 1u) == 0 ? '#' : 'x', r, g, b);
                }
        }

        // ---- flower head: bud -> bloom
        double budGrow = Ease((t - 1.5) / 2.0);
        double bloom = Ease((t - 4.0) / 4.0);
        double hs = budGrow * (0.25 + 0.75 * bloom);
        double hx = cx + topDx, hy = gy - Hs;
        headX = hx; headY = hy; headScale = hs; headR = rr * hs;
        seedsShown = 0;
        if (hs < 0.03) return;

        double rrNow = rr * hs;
        double Rd = 0.55 * rrNow;
        double tip = rrNow * (1.0 + 0.03 * Math.Sin(t * 3.0));
        double lobe = 0.2 + 0.8 * bloom;
        double ringR = Rd * 1.2 + 0.6;
        double rot = t * 0.15;

        int hx0 = (int)(hx - 2.0 * (tip + 1) - 2), hx1 = (int)(hx + 2.0 * (tip + 1) + 2);
        int hy0 = (int)(hy - tip - 2), hy1 = (int)(hy + tip + 2);
        for (int y = hy0; y <= hy1; y++)
            for (int x = hx0; x <= hx1; x++)
            {
                double dx = (x - hx) / 2.0, dy = y - hy;
                double r = Math.Sqrt(dx * dx + dy * dy);
                if (r > tip + 1.0) continue;
                if (r <= Rd) { Put(x, y, '.', 70, 40, 14); continue; }
                double th = Math.Atan2(dy, dx);
                double a1 = 7.0 * (th - rot);
                double f1 = Rd + (tip - Rd) * lobe * Math.Pow(Math.Abs(Math.Cos(a1)), 0.55);
                double f2 = Rd + (tip * 0.9 - Rd) * lobe * Math.Pow(Math.Abs(Math.Sin(a1)), 0.55);
                if (r <= f1)
                {
                    double q = (r - Rd) / Math.Max(0.01, f1 - Rd);
                    char c = q < 0.25 ? '@' : (q < 0.6 ? '#' : (q < 0.88 ? '%' : '*'));
                    if ((Hash(x, y, (int)(t * 5.0)) % 37u) == 0) c = (Hash(y, x, 9) & 1u) == 0 ? '0' : '1';
                    Put(x, y, c, (int)Lerp(236, 255, q), (int)Lerp(112, 236, q), (int)Lerp(6, 90, q));
                }
                else if (r <= f2)
                {
                    double q = (r - Rd) / Math.Max(0.01, f2 - Rd);
                    char c = q < 0.5 ? '%' : (q < 0.85 ? '+' : '*');
                    Put(x, y, c, (int)Lerp(180, 230, q), (int)Lerp(80, 160, q), (int)Lerp(4, 25, q));
                }
                else if (r <= ringR)
                    Put(x, y, '%', 50, 150, 60);
            }

        // seed head: golden-angle spiral made of flickering 0s and 1s
        int count = (int)(SeedCount * Ease((t - 4.5) / 3.5));
        seedsShown = count;
        for (int i = 0; i < count; i++)
        {
            double rad = Rd * 0.97 * Math.Sqrt((i + 0.5) / SeedCount);
            double a = i * Golden + t * 0.2;
            int sx = (int)Math.Round(hx + rad * Math.Cos(a) * 2.0);
            int sy = (int)Math.Round(hy + rad * Math.Sin(a));
            double u = rad / Rd;
            char c = (Hash(i, 0, (int)(t * 2.0)) & 1u) == 0 ? '0' : '1';
            Put(sx, sy, c, (int)Lerp(110, 235, u), (int)Lerp(60, 165, u), (int)Lerp(18, 40, u));
        }
    }

    static void DrawBee()
    {
        double tb = t - 6.5;
        if (tb < 0) { beeOn = false; return; }
        beeOn = true;
        double enter = 1.0 - EaseOut(Clamp01(tb / 3.5));
        double om = 0.9;
        double bx = headX + 2.0 * headR * 1.25 * Math.Sin(om * tb) + enter * W * 0.6;
        double by = headY + headR * 0.25 + headR * 0.85 * Math.Sin(2.0 * om * tb) - enter * 5.0;
        int x = (int)Math.Round(bx), y = (int)Math.Round(by);
        string wings = (((int)(t * 14.0)) & 1) == 0 ? "\\ /" : "- -";
        for (int k = 0; k < 3; k++)
            if (wings[k] != ' ') Put(x - 1 + k, y - 1, wings[k], 120, 230, 255);
        Put(x - 1, y, '{', 255, 230, 60);
        Put(x, y, '@', 255, 255, 255);
        Put(x + 1, y, '}', 255, 230, 60);
    }

    static void DrawPollen()
    {
        if (t > 5.5 && headScale > 0.9)
        {
            spawnAcc += dt * 14.0;
            while (spawnAcc >= 1.0)
            {
                spawnAcc -= 1.0;
                double a = rng.NextDouble() * Math.PI * 2.0;
                double r = Math.Sqrt(rng.NextDouble()) * headR * 0.5;
                pollen.Add(new double[] {
                    headX + Math.Cos(a) * r * 2.0, headY + Math.Sin(a) * r,
                    (rng.NextDouble() - 0.5) * 3.0 + wind * 2.0, -(1.5 + rng.NextDouble() * 3.5),
                    0.0, 2.5 + rng.NextDouble() * 2.5 });
            }
        }
        for (int i = pollen.Count - 1; i >= 0; i--)
        {
            double[] p = pollen[i];
            p[4] += dt;
            p[0] += p[2] * dt;
            p[1] += p[3] * dt;
            if (p[4] >= p[5]) { pollen.RemoveAt(i); continue; }
            double f = p[4] / p[5];
            char c = f < 0.35 ? '*' : (f < 0.7 ? '+' : '.');
            double k = 1.0 - f * 0.6;
            Put((int)Math.Round(p[0]), (int)Math.Round(p[1]), c, (int)(255 * k), (int)(230 * k), (int)(90 * k));
        }
    }

    static void DrawGrass()
    {
        double gs = EaseOut(Clamp01((t - 0.3) / 1.5));
        for (int x = 0; x < W; x++)
        {
            uint hh = Hash(x, 99, 3);
            if ((hh % 3u) != 0) continue;
            int bh = 1 + (int)((hh / 3u) % 3u);
            int hgt = (int)Math.Round(bh * gs);
            int off = 0;
            for (int k = 1; k <= hgt; k++)
            {
                double sw = (Math.Sin(t * 1.7 + x * 0.35) * 0.9 + wind * 1.4) * (k / (double)bh);
                off = (int)Math.Round(sw);
                char c = off > 0 ? '/' : (off < 0 ? '\\' : '|');
                Put(x + off, gy - k, c, 35 + (int)(hh % 40u), 150 + (int)(hh % 90u), 55);
            }
            if ((hh % 23u) == 0 && hgt >= 2) Put(x + off, gy - hgt - 1, '@', 255, 120, 180);
        }
    }

    static void DrawBanner()
    {
        if (t < 8.3 || t > 12.0) return;
        string s = "[[ ACCESS GRANTED ]]";
        int x = (W - s.Length) / 2;
        bool hi = (t - 8.3) > 1.5 || (((int)(t * 6.0)) & 1) == 0;
        for (int k = 0; k < s.Length; k++)
            Put(x + k, 1, s[k], hi ? 0 : 200, 255, hi ? 70 : 200);
    }

    static void Glitch()
    {
        if (t < 2.0) return;
        int slot = (int)(t * 8.0);
        if ((Hash(slot, 7, 7) % 31u) != 0) return;
        char[] tc = new char[W];
        int[] tl = new int[W];
        for (int k = 0; k < 4; k++)
        {
            int row = (int)(Hash(slot, k, 1) % (uint)GH);
            int sh = (int)(Hash(slot, k, 2) % 13u) - 6;
            if (sh == 0) sh = 4;
            int rs = row * W;
            for (int x = 0; x < W; x++)
            {
                int sx = ((x - sh) % W + W) % W;
                tc[x] = ch[rs + sx];
                tl[x] = col[rs + sx];
            }
            for (int x = 0; x < W; x++) { ch[rs + x] = tc[x]; col[rs + x] = tl[x]; }
        }
        for (int k = 0; k < 40; k++)
        {
            int x = (int)(Hash(slot, k, 3) % (uint)W);
            int y = (int)(Hash(slot, k, 4) % (uint)GH);
            Put(x, y, Glyph(x, y, slot), 0, 255, 90);
        }
    }
}
'@

# ---------------------------------------------------------------------------
#  Launcher (safe for `irm ... | iex`: no exit/param/#requires, cleans up after itself)
# ---------------------------------------------------------------------------
if ($Host.Name -eq 'Windows PowerShell ISE Host') {
    Write-Host "SUNFLOWER.EXE needs a real console. Open Windows Terminal or a normal PowerShell window (not the ISE) and run it again." -ForegroundColor Yellow
}
elseif ([Console]::IsOutputRedirected -or [Console]::IsInputRedirected) {
    Write-Host "SUNFLOWER.EXE needs an interactive console (output/input is redirected)." -ForegroundColor Yellow
}
else {
    try {
        # Compile once per session; re-running in the same window reuses the loaded type.
        if (-not ('MatrixSunflower' -as [type])) {
            Add-Type -TypeDefinition $sunflowerSource
        }
        [MatrixSunflower]::Run()
    }
    catch {
        Write-Host "SUNFLOWER.EXE crashed: $($_.Exception.Message)" -ForegroundColor Red
    }
}

Remove-Variable sunflowerSource -ErrorAction SilentlyContinue