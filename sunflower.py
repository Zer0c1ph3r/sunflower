#!/usr/bin/env python3
# ---------------------------------------------------------------------------
#  SUNFLOWER.EXE  //  terminal edition, hacker vibe   (Linux / macOS)
#  Matrix rain + ASCII sunflower that "compiles" itself into existence.
#
#  Needs: Python 3.6+ (standard library only) and a 24-bit-colour terminal
#         (GNOME Terminal, Konsole, kitty, alacritty, iTerm2, WezTerm, ...).
#
#  Run:   python3 sunflower_matrix.py
#  Keys:  R / Space = replant      Q / Esc / Ctrl+C = quit
# ---------------------------------------------------------------------------
import math
import os
import random
import select
import shutil
import sys
import termios
import time
import tty

ESC = "\x1b["
GLYPHS = "01ABCDEF23456789<>/\\|{}[]=+*#$%&@!?:;~^"
SEED_COUNT = 230
GOLDEN = 2.399963229728653
M32 = 0xFFFFFFFF

# u (along stem), dir (-1 left / +1 right), angle deg, length (x gy), phase
LEAF_DATA = [
    (0.26, -1.0, 28.0, 0.28, 0.0),
    (0.44, 1.0, 34.0, 0.25, 1.7),
    (0.62, -1.0, 40.0, 0.18, 3.1),
]
BOOT_AT = [0.0, 0.9, 1.5, 2.1, 2.8, 3.6, 4.6, 6.5]
BOOT_TEXT = [
    "root@bloom:~# ./sunflower.exe --grow --no-sandbox",
    "[ OK ] mounting /dev/soil",
    "[ OK ] injecting seed payload",
    "[ .. ] bypassing winter firewall",
    "[ OK ] photosynthesis daemon online",
    "[ OK ] stem.grow() -> 100%",
    "[ >> ] decrypting petals ...",
    "[WARN] bee.exe detected on port 8080",
]


# ------------------------------------------------------------------ helpers
def cl(v):
    return 0 if v < 0 else (255 if v > 255 else int(v))


def clamp01(v):
    return 0.0 if v < 0 else (1.0 if v > 1 else v)


def ease(x):
    x = clamp01(x)
    return x * x * (3.0 - 2.0 * x)


def ease_out(x):
    x = clamp01(x)
    v = 1.0 - x
    return 1.0 - v * v * v


def lerp(a, b, u):
    return a + (b - a) * u


def hash3(a, b, c):
    """32-bit integer hash -> deterministic 'randomness' per (x, y, time-slot)."""
    h = (a * 374761393 + b * 668265263 + c * 2246822519 + 1013904223) & M32
    h ^= h >> 13
    h = (h * 1274126177) & M32
    h ^= h >> 16
    return h


def glyph(x, y, s):
    return GLYPHS[hash3(x, y, s) % len(GLYPHS)]


def bez(a, b, c, d, u):
    v = 1.0 - u
    return (
        v * v * v * a[0] + 3 * v * v * u * b[0] + 3 * v * u * u * c[0] + u * u * u * d[0],
        v * v * v * a[1] + 3 * v * v * u * b[1] + 3 * v * u * u * c[1] + u * u * u * d[1],
    )


# ------------------------------------------------------------------ scene
class Scene:
    def __init__(self, w, h):
        self.rng = random.Random(1337)
        self.pollen = []
        self.spawn_acc = 0.0
        self.t = 0.0
        self.dt = 0.0
        self.wind = 0.0
        self.head_x = self.head_y = self.head_r = self.head_scale = 0.0
        self.seeds_shown = 0
        self.bee_on = False
        self.sgr_cache = {}
        self.resize(w, h)

    def resize(self, w, h):
        self.W = max(20, w)
        self.H = max(12, h)
        self.GH = self.H - 1                 # last row is the status bar
        self.gy = max(8, self.GH - 4)        # ground row
        n = self.W * self.GH
        self.ch = [" "] * n
        self.col = [0] * n
        self.col_len = [6 + self.rng.randrange(16) for _ in range(self.W)]
        self.col_speed = [5.0 + self.rng.random() * 14.0 for _ in range(self.W)]
        self.col_off = [self.rng.random() * (self.GH + self.col_len[x]) for x in range(self.W)]

    def put(self, x, y, c, r, g, b):
        if x < 0 or y < 0 or x >= self.W or y >= self.GH:
            return
        i = y * self.W + x
        self.ch[i] = c
        self.col[i] = (cl(r) << 16) | (cl(g) << 8) | cl(b)

    # ---------------------------------------------------------- render
    def render(self):
        n = self.W * self.GH
        self.ch = [" "] * n
        self.col = [0] * n
        t = self.t
        self.wind = (math.sin(t * 0.7) * 0.6 + math.sin(t * 1.9 + 1.0) * 0.25
                     + math.sin(t * 0.23) * 0.15)
        self.draw_rain()
        self.draw_ground()
        self.draw_boot()
        self.draw_flower()
        self.draw_bee()
        self.draw_pollen()
        self.draw_grass()
        self.draw_banner()
        self.glitch()

    def draw_rain(self):
        t, W, GH = self.t, self.W, self.GH
        for x in range(W):
            ln = self.col_len[x]
            cyc = GH + ln + 4.0
            pos = (self.col_off[x] + t * self.col_speed[x]) % cyc
            y0 = max(0, math.floor(pos - ln))
            y1 = min(GH - 1, math.floor(pos))
            for y in range(y0, y1 + 1):
                d = pos - y
                if d < 0 or d >= ln:
                    continue
                if d < 1.0:
                    self.put(x, y, glyph(x, y, int(t * 30.0)), 200, 255, 215)
                else:
                    k = 1.0 - d / ln
                    self.put(x, y, glyph(x, y, int(t * 3.0) + x),
                             0, 28 + 150 * k * k, 6 + 34 * k)

    def draw_ground(self):
        t, W, GH, gy = self.t, self.W, self.GH, self.gy
        for y in range(gy, GH):
            for x in range(W):
                if y == gy:
                    self.put(x, y, "#" if hash3(x, 5, 5) % 7 == 0 else "=", 40, 175, 85)
                else:
                    f = 1.0 - (y - gy) / (GH - gy + 1) * 0.65
                    c = "0" if (hash3(x, y, int(t * 0.7)) & 1) == 0 else "1"
                    self.put(x, y, c, 20 * f, 105 * f, 45 * f)

    def draw_boot(self):
        t = self.t
        fade = 0.45 if t > 12.0 else 1.0
        for i, s in enumerate(BOOT_TEXT):
            el = t - BOOT_AT[i]
            if el < 0:
                break
            n = min(len(s), int(el * 55.0))
            r, g, b = 200, 255, 200
            if s.startswith("[ OK ]"):
                r, g, b = 80, 255, 120
            elif s.startswith("[ .. ]"):
                r, g, b = 255, 220, 80
            elif s.startswith("[ >> ]"):
                r, g, b = 90, 220, 255
            elif s.startswith("[WARN]"):
                r, g, b = 255, 160, 40
            r, g, b = int(r * fade), int(g * fade), int(b * fade)
            for k in range(n):
                self.put(2 + k, 1 + i, s[k], r, g, b)
            if n < len(s) and (int(t * 8.0) & 1) == 0:
                self.put(2 + n, 1 + i, "_", r, g, b)

    def draw_flower(self):
        t, W, gy, wind = self.t, self.W, self.gy, self.wind
        put = self.put
        cx = W / 2.0
        rr = max(3.0, min(gy * 0.30, W * 0.17))
        stem_rows = max(5.0, gy - rr * 1.3 - 3.0)
        grow = ease_out(clamp01(t / 4.0))
        hs_len = stem_rows * grow
        top_dx = (-3.0 + wind * 5.0) * grow

        p0 = (cx, gy)
        p1 = (cx + top_dx * 0.05, gy - hs_len * 0.40)
        p2 = (cx + top_dx * 0.45, gy - hs_len * 0.80)
        p3 = (cx + top_dx, gy - hs_len)

        # ---- stem
        if hs_len > 0.5:
            steps = int(hs_len * 3.0) + 2
            for i in range(steps + 1):
                u = i / steps
                p = bez(p0, p1, p2, p3, u)
                a = bez(p0, p1, p2, p3, max(0.0, u - 0.02))
                b = bez(p0, p1, p2, p3, min(1.0, u + 0.02))
                vx, vy = (b[0] - a[0]) / 2.0, b[1] - a[1]
                slope = 0.0 if abs(vy) < 1e-6 else vx / (-vy)
                c = "/" if slope > 0.45 else ("\\" if slope < -0.45 else "|")
                x, y = round(p[0]), round(p[1])
                put(x, y, c, 70, 215, 90)
                put(x + 1, y, c, 28, 125, 52)

        # ---- leaves
        for (U, d_, ang, len_frac, ph) in LEAF_DATA:
            ls = ease(clamp01((grow - U) / 0.3))
            if ls <= 0.02:
                continue
            uc = min(1.0, U / max(grow, 0.001))
            bp = bez(p0, p1, p2, p3, uc)
            a = (ang + math.sin(t * 1.8 + ph) * 5.0 + wind * 8.0) * math.pi / 180.0
            dxr, dyr = d_ * math.cos(a), -math.sin(a)
            L = len_frac * gy * ls
            Wd = max(0.8, 0.3 * L)
            bx0, bx1 = int(bp[0] - 2 * L - 3), int(bp[0] + 2 * L + 3)
            by0, by1 = int(bp[1] - L - 3), int(bp[1] + L + 3)
            for y in range(by0, by1 + 1):
                for x in range(bx0, bx1 + 1):
                    vx, vy = (x - bp[0]) / 2.0, y - bp[1]
                    lx = vx * dxr + vy * dyr
                    ly = -vx * dyr + vy * dxr
                    if lx < 0 or lx > L:
                        continue
                    wid = Wd * math.sin(math.pi * lx / L) ** 0.8 + 0.3
                    if abs(ly) > wid:
                        continue
                    k = lx / L
                    r, g, b = lerp(15, 80, k), lerp(95, 225, k), lerp(35, 110, k)
                    if abs(ly) < 0.5:
                        put(x, y, "=", 150, 255, 170)
                    elif abs(ly) > wid * 0.78:
                        put(x, y, "%", r, g, b)
                    else:
                        put(x, y, "#" if (hash3(x, y, 1) & 1) == 0 else "x", r, g, b)

        # ---- flower head: bud -> bloom
        bud_grow = ease((t - 1.5) / 2.0)
        bloom = ease((t - 4.0) / 4.0)
        hs = bud_grow * (0.25 + 0.75 * bloom)
        hx, hy = cx + top_dx, gy - hs_len
        self.head_x, self.head_y, self.head_scale, self.head_r = hx, hy, hs, rr * hs
        self.seeds_shown = 0
        if hs < 0.03:
            return

        rr_now = rr * hs
        Rd = 0.55 * rr_now
        tip = rr_now * (1.0 + 0.03 * math.sin(t * 3.0))
        lobe = 0.2 + 0.8 * bloom
        ring_r = Rd * 1.2 + 0.6
        rot = t * 0.15

        hx0, hx1 = int(hx - 2.0 * (tip + 1) - 2), int(hx + 2.0 * (tip + 1) + 2)
        hy0, hy1 = int(hy - tip - 2), int(hy + tip + 2)
        for y in range(hy0, hy1 + 1):
            for x in range(hx0, hx1 + 1):
                dx, dy = (x - hx) / 2.0, y - hy
                r = math.sqrt(dx * dx + dy * dy)
                if r > tip + 1.0:
                    continue
                if r <= Rd:
                    put(x, y, ".", 70, 40, 14)
                    continue
                th = math.atan2(dy, dx)
                a1 = 7.0 * (th - rot)
                f1 = Rd + (tip - Rd) * lobe * abs(math.cos(a1)) ** 0.55
                f2 = Rd + (tip * 0.9 - Rd) * lobe * abs(math.sin(a1)) ** 0.55
                if r <= f1:
                    q = (r - Rd) / max(0.01, f1 - Rd)
                    c = "@" if q < 0.25 else ("#" if q < 0.6 else ("%" if q < 0.88 else "*"))
                    if hash3(x, y, int(t * 5.0)) % 37 == 0:
                        c = "0" if (hash3(y, x, 9) & 1) == 0 else "1"
                    put(x, y, c, lerp(236, 255, q), lerp(112, 236, q), lerp(6, 90, q))
                elif r <= f2:
                    q = (r - Rd) / max(0.01, f2 - Rd)
                    c = "%" if q < 0.5 else ("+" if q < 0.85 else "*")
                    put(x, y, c, lerp(180, 230, q), lerp(80, 160, q), lerp(4, 25, q))
                elif r <= ring_r:
                    put(x, y, "%", 50, 150, 60)

        # seed head: golden-angle spiral of flickering 0s and 1s
        count = int(SEED_COUNT * ease((t - 4.5) / 3.5))
        self.seeds_shown = count
        for i in range(count):
            rad = Rd * 0.97 * math.sqrt((i + 0.5) / SEED_COUNT)
            a = i * GOLDEN + t * 0.2
            sx = round(hx + rad * math.cos(a) * 2.0)
            sy = round(hy + rad * math.sin(a))
            u = rad / Rd
            c = "0" if (hash3(i, 0, int(t * 2.0)) & 1) == 0 else "1"
            put(sx, sy, c, lerp(110, 235, u), lerp(60, 165, u), lerp(18, 40, u))

    def draw_bee(self):
        t = self.t
        tb = t - 6.5
        if tb < 0:
            self.bee_on = False
            return
        self.bee_on = True
        enter = 1.0 - ease_out(clamp01(tb / 3.5))
        om = 0.9
        hr = self.head_r
        bx = self.head_x + 2.0 * hr * 1.25 * math.sin(om * tb) + enter * self.W * 0.6
        by = self.head_y + hr * 0.25 + hr * 0.85 * math.sin(2.0 * om * tb) - enter * 5.0
        x, y = round(bx), round(by)
        wings = "\\ /" if (int(t * 14.0) & 1) == 0 else "- -"
        for k in range(3):
            if wings[k] != " ":
                self.put(x - 1 + k, y - 1, wings[k], 120, 230, 255)
        self.put(x - 1, y, "{", 255, 230, 60)
        self.put(x, y, "@", 255, 255, 255)
        self.put(x + 1, y, "}", 255, 230, 60)

    def draw_pollen(self):
        t, dt, rng = self.t, self.dt, self.rng
        if t > 5.5 and self.head_scale > 0.9:
            self.spawn_acc += dt * 14.0
            while self.spawn_acc >= 1.0:
                self.spawn_acc -= 1.0
                a = rng.random() * math.pi * 2.0
                r = math.sqrt(rng.random()) * self.head_r * 0.5
                self.pollen.append([
                    self.head_x + math.cos(a) * r * 2.0, self.head_y + math.sin(a) * r,
                    (rng.random() - 0.5) * 3.0 + self.wind * 2.0, -(1.5 + rng.random() * 3.5),
                    0.0, 2.5 + rng.random() * 2.5])
        alive = []
        for p in self.pollen:
            p[4] += dt
            p[0] += p[2] * dt
            p[1] += p[3] * dt
            if p[4] >= p[5]:
                continue
            alive.append(p)
            f = p[4] / p[5]
            c = "*" if f < 0.35 else ("+" if f < 0.7 else ".")
            k = 1.0 - f * 0.6
            self.put(round(p[0]), round(p[1]), c, 255 * k, 230 * k, 90 * k)
        self.pollen = alive

    def draw_grass(self):
        t, W, gy, wind = self.t, self.W, self.gy, self.wind
        gs = ease_out(clamp01((t - 0.3) / 1.5))
        for x in range(W):
            hh = hash3(x, 99, 3)
            if hh % 3 != 0:
                continue
            bh = 1 + (hh // 3) % 3
            hgt = round(bh * gs)
            off = 0
            for k in range(1, hgt + 1):
                sw = (math.sin(t * 1.7 + x * 0.35) * 0.9 + wind * 1.4) * (k / bh)
                off = round(sw)
                c = "/" if off > 0 else ("\\" if off < 0 else "|")
                self.put(x + off, gy - k, c, 35 + hh % 40, 150 + hh % 90, 55)
            if hh % 23 == 0 and hgt >= 2:
                self.put(x + off, gy - hgt - 1, "@", 255, 120, 180)

    def draw_banner(self):
        t = self.t
        if t < 8.3 or t > 12.0:
            return
        s = "[[ ACCESS GRANTED ]]"
        x = (self.W - len(s)) // 2
        hi = (t - 8.3) > 1.5 or (int(t * 6.0) & 1) == 0
        for k, c in enumerate(s):
            self.put(x + k, 1, c, 0 if hi else 200, 255, 70 if hi else 200)

    def glitch(self):
        t, W, GH = self.t, self.W, self.GH
        if t < 2.0:
            return
        slot = int(t * 8.0)
        if hash3(slot, 7, 7) % 31 != 0:
            return
        for k in range(4):
            row = hash3(slot, k, 1) % GH
            sh = hash3(slot, k, 2) % 13 - 6
            if sh == 0:
                sh = 4
            rs = row * W
            seg_c = self.ch[rs:rs + W]
            seg_l = self.col[rs:rs + W]
            sh %= W
            self.ch[rs:rs + W] = seg_c[-sh:] + seg_c[:-sh]
            self.col[rs:rs + W] = seg_l[-sh:] + seg_l[:-sh]
        for k in range(40):
            x = hash3(slot, k, 3) % W
            y = hash3(slot, k, 4) % GH
            self.put(x, y, glyph(x, y, slot), 0, 255, 90)

    # ---------------------------------------------------------- output
    def build_output(self):
        t, W, GH = self.t, self.W, self.GH
        out = []
        scan_y = (t * 7.0) % GH
        prev = -1
        ch, col, cache = self.ch, self.col, self.sgr_cache
        for y in range(GH):
            m = 1.0 + 0.45 * max(0.0, 1.0 - abs(y - scan_y) / 2.5)
            out.append("%s%d;1H" % (ESC, y + 1))
            row = y * W
            for x in range(W):
                c = ch[row + x]
                if c == " ":
                    out.append(" ")
                    continue
                v = col[row + x]
                r = min(255, int(((v >> 16) & 255) * m)) & 0xF0
                g = min(255, int(((v >> 8) & 255) * m)) & 0xF0
                b = min(255, int((v & 255) * m)) & 0xF0
                q = (r << 16) | (g << 8) | b
                if q != prev:
                    s = cache.get(q)
                    if s is None:
                        s = "%s38;2;%d;%d;%dm" % (ESC, r, g, b)
                        cache[q] = s
                    out.append(s)
                    prev = q
                out.append(c)

        bloom_pct = int(ease((t - 4.0) / 4.0) * 100.0)
        st = (" SUNFLOWER.EXE | bloom:%03d%% | seeds:%d/%d | wind:%+.2f | bee:%s"
              " | [R]eplant [Q]uit") % (bloom_pct, self.seeds_shown, SEED_COUNT, self.wind,
                                        "ONLINE" if self.bee_on else "------")
        st = st[:W - 1].ljust(W - 1)
        out.append("%s%d;1H%s48;2;0;230;70m%s38;2;0;0;0m%s%s48;2;0;0;0m"
                   % (ESC, self.H, ESC, ESC, st, ESC))
        return "".join(out)


# ------------------------------------------------------------------ main loop
def term_size():
    s = shutil.get_terminal_size((120, 36))
    return s.columns, s.lines


def main():
    if not (sys.stdin.isatty() and sys.stdout.isatty()):
        print("Please run this in a real terminal.")
        return 1

    fd = sys.stdin.fileno()
    old_attrs = termios.tcgetattr(fd)
    out = sys.stdout
    w, h = term_size()
    scene = Scene(w, h)
    last_size = (w, h)

    try:
        tty.setcbreak(fd)
        out.write("\x1b]0;root@bloom: ~/sunflower.exe\x07")
        out.write(ESC + "?1049h" + ESC + "?25l" + ESC + "?7l" + ESC + "48;2;0;0;0m" + ESC + "2J")
        out.flush()

        life_start = time.perf_counter()
        last = life_start
        quit_ = False
        while not quit_:
            frame_start = time.perf_counter()

            while select.select([fd], [], [], 0)[0]:
                data = os.read(fd, 64)
                if not data:
                    break
                if data == b"\x1b" or b"q" in data or b"Q" in data:
                    quit_ = True
                elif any(k in data for k in (b"r", b"R", b" ")):
                    life_start = time.perf_counter()
                    scene.pollen = []
            if quit_:
                break

            size = term_size()
            if size != last_size:
                scene.resize(*size)
                last_size = size
                out.write(ESC + "48;2;0;0;0m" + ESC + "2J")

            now = time.perf_counter()
            scene.dt = min(0.1, now - last)
            last = now
            scene.t = now - life_start

            scene.render()
            out.write(scene.build_output())
            out.flush()

            wait = 1.0 / 30.0 - (time.perf_counter() - frame_start)
            if wait > 0.001:
                time.sleep(wait)
    except KeyboardInterrupt:
        pass
    finally:
        out.write(ESC + "0m" + ESC + "?7h" + ESC + "?25h" + ESC + "?1049l")
        out.flush()
        termios.tcsetattr(fd, termios.TCSADRAIN, old_attrs)
    return 0


if __name__ == "__main__":
    sys.exit(main())
