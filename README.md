# SUNFLOWER.EXE

A terminal sunflower that "compiles" itself into existence, wrapped in Matrix-style digital rain.

Fake boot log, a stem that grows out of binary soil, leaves that sprout as it passes them, a bud that blooms into a golden-angle seed spiral made of flickering `0`s and `1`s, drifting pollen, and a bee (`{@}`) that shows up uninvited. It's all drawn with ASCII characters and 24-bit colour, at about 30 FPS, in your terminal.

```
root@bloom:~# ./sunflower.exe --grow --no-sandbox
[ OK ] mounting /dev/soil
[ OK ] injecting seed payload
[ .. ] bypassing winter firewall
[ OK ] photosynthesis daemon online
[ OK ] stem.grow() -> 100%
[ >> ] decrypting petals ...
[WARN] bee.exe detected on port 8080
```

## Quick start

Open **Windows Terminal** or a normal PowerShell window and run:

```powershell
irm https://raw.githubusercontent.com/Zer0c1ph3r/sunflower/main/sunflower.ps1 | iex
```

That's it. No install, no admin rights, nothing written to disk.

> **Tip:** piping a script from the internet straight into `iex` means you're running code you haven't read. The script is a single file, so [read it first](sunflower.ps1), or use one of the options below.

## Other ways to run it

**Download, then run** (lets you inspect it first):

```powershell
irm https://raw.githubusercontent.com/Zer0c1ph3r/sunflower/main/sunflower.ps1 -OutFile sunflower.ps1
powershell -ExecutionPolicy Bypass -File .\sunflower.ps1
```

**Double-click launcher** (from a clone of this repo):

```
run_sunflower.bat
```

The launcher resizes the console to 120x36 and starts the script with `-NoProfile -ExecutionPolicy Bypass`, so it works even where scripts are normally blocked.

## Controls

| Key | Action |
| --- | --- |
| `R` or `Space` | Replant (restart the animation) |
| `Q`, `Esc` or `Ctrl+C` | Quit |

The status bar at the bottom shows live stats: bloom %, seeds rendered, wind, and whether the bee is online.

## Requirements

- Windows 10 or 11
- Windows PowerShell 5.1 (built in) or PowerShell 7+
- A terminal that supports ANSI / virtual terminal sequences and true colour. **Windows Terminal** is recommended; the classic console host on Windows 10/11 also works.
- Roughly 80x24 or larger. Bigger windows look better, because the flower scales with the window and re-lays itself out if you resize.

**Not supported:** PowerShell ISE (it has no real console), or running with input/output redirected. The script detects both and prints a message instead of crashing.

## How it works

The whole thing lives in one `.ps1` file. PowerShell compiles an embedded C# class with `Add-Type`, then calls it. No external dependencies.

- **Rendering:** each frame is drawn into a character and colour buffer, then flushed in one write as ANSI escape codes. Colours are quantised so that unchanged neighbouring cells reuse the previous colour code, which keeps output small and flicker-free. It runs on the terminal's alternate screen buffer, so your scrollback is untouched when you quit.
- **Stem and leaves:** the stem is a cubic Bezier curve that sways with a procedural wind. Leaves are rotated, tapered shapes that sprout when the stem reaches their attachment point.
- **Seed head:** seeds follow [Vogel's model](https://en.wikipedia.org/wiki/Fermat%27s_spiral#Fermat's_spiral_and_phyllotaxis) with the golden angle (about 137.5 degrees), the same pattern real sunflowers use.
- **Digital rain:** each column has its own length and speed, with a bright head and a fading tail. A scanline sweeps the screen and the output glitches now and then.
- **Clean exit:** on quit it restores your cursor, line wrap, console mode, window title, and Ctrl+C handling, so your PowerShell session is left as it was. You can run it again in the same window.

## Troubleshooting

**Garbled characters or visible `[48;2;...m` codes**
Your console isn't processing ANSI sequences. Use Windows Terminal, or run `powershell` from a recent Windows 10/11 console window.

**"needs a real console" message**
You're in PowerShell ISE or a redirected session. Open Windows Terminal or a regular PowerShell window.

**Colours look flat**
Your terminal may not support true (24-bit) colour. Windows Terminal does.

**The window size doesn't change when I use the `.bat` launcher**
`mode con` only resizes the classic console host. Windows Terminal ignores it. Resize the window yourself and the animation adapts.

**I pushed an update but I still see the old version**
The compiled class stays loaded for the lifetime of a PowerShell session. Open a new PowerShell window to pick up changes.

## Repo contents

| File | Description |
| --- | --- |
| `sunflower.ps1` | The main script: PowerShell launcher plus embedded C# renderer |
| `run_sunflower.bat` | Double-click launcher for Windows |
| `sunflower.py` | Python version |
| `README.md` | You are here |

## License

Add your license of choice here (for example MIT).

---

*Made with `0`s, `1`s, and a bee that won't leave.*