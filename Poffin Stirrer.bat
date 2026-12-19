<# :
@echo off
title Poffin Stirrer by 7decibel
set "POFFIN_FILE=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:POFFIN_FILE))"
pause
exit /b
#>
# Poffin Stirrer: auto-stirs Poffins in Pokemon DPPT (+ Kaizo, Renegade, blah blah) on DeSmuME / melonDS.

# Settings
$EMU_PATTERN   = 'desmume|melonds'

$AUTO_TARGET   = 2600
$AUTO_GAIN     = 0.0009
$AUTO_MAX_RPS  = 4.0

$POT_X         = 128
$POT_Y         = 97
$POT_RADIUS    = 45

$ARROW_RADIUS  = 60
$ARROW_INNER   = 32
$ARROW_STEP    = 2
$ARROW_MIN     = 60
$CHECK_EVERY   = 0.06
$CENTER_RADIUS = 18
$CENTER_MAX    = 8
$ARROW_SECTORS = 7
$SECTOR_MIN    = 10
$ARROW_HITS    = 3
$ARROW_WINDOW  = 1.0

$SCREEN_GAP    = 0
$LAYOUT        = 'vertical'   # 'vertical' or 'horizontal'
$MELON_MENU_PX = 21
$EXTRA_TOP_PX  = 0

$VK_PREVIEW = 0xBA  # ;
$VK_AUTO    = 0xDE  # '
$VK_LAYOUT  = 0x4D  # M

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Drawing;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading;
[StructLayout(LayoutKind.Sequential)] public struct PRect { public int L, T, R, B; }
[StructLayout(LayoutKind.Sequential)] public struct PPoint { public int X, Y; }

// Windows API calls and screen reading code. Not hackerman shit
public static class W {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out PRect r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref PPoint p);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);

    // Captures the pot area and counts arrow-colored pixels: { blue, green, samples, center, slices }.
    public static int[] ScanArrow(double bx, double by, double s,
                                  int cx, int cy, int radius, int step, int centerR, int sectorMin, int inner) {
        int left = (int)Math.Floor(bx + (cx - radius) * s);
        int top  = (int)Math.Floor(by + (cy - radius) * s);
        int size = (int)Math.Ceiling(2 * radius * s) + 2;
        using (Bitmap bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb)) {
            using (Graphics g = Graphics.FromImage(bmp)) {
                g.CopyFromScreen(left, top, 0, 0, new Size(size, size));
            }
            return CountArrow(bmp, left, top, bx, by, s, cx, cy, radius, step, centerR, sectorMin, inner);
        }
    }

    // Counts arrow-colored pixels on an already-captured bmp
    public static int[] CountArrow(Bitmap bmp, int left, int top, double bx, double by,
                                   double s, int cx, int cy, int radius, int step, int centerR, int sectorMin, int inner) {
        int blue = 0, green = 0, n = 0, center = 0;
        int[] sliceB = new int[12], sliceG = new int[12];
        int bw = bmp.Width, bh = bmp.Height;
        {
            BitmapData d = bmp.LockBits(new Rectangle(0, 0, bw, bh),
                                        ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try {
                byte[] buf = new byte[d.Stride * bh];
                Marshal.Copy(d.Scan0, buf, 0, buf.Length);
                for (int dy = -radius; dy <= radius; dy += step) {
                    for (int dx = -radius; dx <= radius; dx += step) {
                        if (dx * dx + dy * dy > radius * radius) continue;
                        int px = (int)(bx + (cx + dx + 0.5) * s) - left;
                        int py = (int)(by + (cy + dy + 0.5) * s) - top;
                        if (px < 0 || py < 0 || px >= bw || py >= bh) continue;
                        int o = py * d.Stride + px * 4;
                        int b = buf[o], gr = buf[o + 1], r = buf[o + 2];
                        n++;
                        bool isBlue = b >= 200 && b - r >= 40 && b - gr >= 15;
                        bool isGreen = !isBlue && gr >= 180 && gr - r >= 30 && gr - b >= 30;
                        int d2 = dx * dx + dy * dy;
                        if ((isBlue || isGreen) && d2 < centerR * centerR) center++;
                        if (d2 < inner * inner) continue;
                        if (isBlue) blue++;
                        if (isGreen) green++;
                        if (isBlue || isGreen) {
                            int k = (int)((Math.Atan2(dy, dx) + Math.PI) / (2 * Math.PI) * 12) % 12;
                            if (isBlue) sliceB[k]++; else sliceG[k]++;
                        }
                    }
                }
            } finally { bmp.UnlockBits(d); }
        }
        int sectors = 0;
        foreach (int c in (blue >= green ? sliceB : sliceG)) if (c >= sectorMin) sectors++;
        return new int[] { blue, green, n, center, sectors };
    }
}

// The game's stirring math (COURTESY of pret/pokeplatinum, thank u very mucho)
public class PoffinModel {
    static readonly int[] K = { 8, 7, 7 };
    static readonly int[] FRICTION = { 64, 72, 80 };
    public const int CAP = 3640, SLOW = 910;

    public int V;
    public int Stage;
    public int Rotations;
    public int StageTicks;
    int angle, px, py; bool wasHeld;

    public void Reset() { V = 0; Stage = 0; Rotations = 0; StageTicks = 0; angle = 0; wasHeld = false; }

    // arc length between two stylus positions
    static int Arc(int x0, int y0, int x1, int y1) {
        double n = Math.Sqrt((double)x0 * x0 + (double)y0 * y0);
        int r = 0;
        if (n > 0) r = Math.Abs((int)Math.Floor((y0 * (x1 - x0) + x0 * (y1 - y0)) / n));
        long cross = (long)x0 * y1 - (long)x1 * y0;
        return cross <= 0 ? -r : r;
    }

    // Advances one game tick given the stylus position.
    public void Step(int x, int y, bool held, int arrow) {
        if (Stage >= 3) return;
        if (StageTicks == 20 * 30 || Rotations >= 16) {
            Stage++; StageTicks = 0; Rotations = 0;
            if (Stage >= 3) return;
        }
        StageTicks++;

        int push = 0;
        if (held) {
            if (!wasHeld) { px = x; py = y; }
            push = Arc(px - 128, py - 96, x - 128, y - 96) * 160;
            double dist = Math.Sqrt((x - 128.0) * (x - 128.0) + (y - 96.0) * (y - 96.0));
            double grow = 1.0 + 0.25 * Math.Max(0, Math.Abs(V) - SLOW) / (CAP - SLOW);
            int limit = (int)(grow * 64) + 8;
            if (dist < 16) push /= 2;
            else if (dist > limit) push = 0;
            px = x; py = y;
        }
        wasHeld = held;

        int k = K[Stage] * 4096 / 204;
        V += (int)(((long)push * k) >> 12);
        int f = FRICTION[Stage];
        if (V > 0) V = Math.Max(0, V - f);
        else if (V < 0) V = Math.Min(0, V + f);
        V = Math.Max(-CAP, Math.Min(CAP, V));

        int old = angle;
        angle += (V / 160) * 0xFFFF / 427;
        if (arrow > 0 && V >= 0 && (old & 0xFFFF) > (angle & 0xFFFF)) Rotations++;
        if (arrow < 0 && V < 0 && (old & 0xFFFF) < (angle & 0xFFFF)) Rotations++;
    }

    // Stirring speed math to cancel the batter's friction
    public static double BalanceRps(int stage, double r) {
        int st = Math.Min(stage, 2);
        double push = FRICTION[st] * 204.0 / K[st];
        double pxPerTick = (push / 160 + 0.5) / (2 / Math.PI);
        return pxPerTick / r * 30 / (2 * Math.PI);
    }
}

// Moves the mouse around the pot on its own thread and holds the batter at the target speed
// per the mathy math
public static class Stirrer {
    [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);
    [DllImport("winmm.dll")] static extern uint timeEndPeriod(uint ms);
    const uint LEFTDOWN = 0x0002, LEFTUP = 0x0004;

    static readonly object L = new object();
    static double bx, by, scale, potX, potY, potR;
    const double PREVIEW_RPS = 0.7;
    static int dir;
    static bool stirring;
    static double target, gain, maxRps;
    static volatile bool run;
    static Thread th;
    static bool down;          // is the left button held?

    // Lets go of the mouse button if the window is closed mid-stir.
    delegate bool CtrlHandler(int ctrlType);
    [DllImport("kernel32.dll")] static extern bool SetConsoleCtrlHandler(CtrlHandler h, bool add);
    static readonly CtrlHandler onClose = OnClose;
    static bool OnClose(int ctrlType) {
        lock (L) {
            run = false; dir = 0; stirring = false;
            if (down) { W.mouse_event(LEFTUP, 0, 0, 0, UIntPtr.Zero); down = false; }
        }
        return false;
    }

    public static readonly PoffinModel Model = new PoffinModel();

    public static void SetGeometry(double x, double y, double s, double cx, double cy, double r) {
        lock (L) { bx = x; by = y; scale = s; potX = cx; potY = cy; potR = r; }
    }
    public static void Preview() { lock (L) { dir = 1; stirring = false; } }
    public static void Stir(int arrow, double batterTarget, double g, double maxSpeed) {
        lock (L) { dir = arrow; stirring = true; target = batterTarget; gain = g; maxRps = maxSpeed; }
    }
    public static void Off() { lock (L) { dir = 0; stirring = false; } }
    public static void ResetModel() { lock (L) { Model.Reset(); } }

    public static void Start() {
        SetConsoleCtrlHandler(onClose, true);
        run = true;
        th = new Thread(Loop);
        th.IsBackground = true;
        th.Priority = ThreadPriority.AboveNormal;
        th.Start();
    }

    public static void Stop() {
        run = false;
        if (th != null) th.Join(1000);
    }

    // every 1ms, move the cursor, press/release the button, tick the model
    static void Loop() {
        timeBeginPeriod(1);
        Stopwatch sw = Stopwatch.StartNew();
        double angle = 0, last = 0, nextTick = 0;
        int sx = 0, sy = 0;
        try {
            while (run) {
                double now = sw.Elapsed.TotalSeconds;
                double dt = Math.Min(now - last, 0.02);
                last = now;
                lock (L) {
                    double rps = PREVIEW_RPS;
                    if (stirring && dir != 0) {
                        double err = target * dir - Model.V;
                        rps = PoffinModel.BalanceRps(Model.Stage, potR) + err * gain * dir;
                        rps = Math.Max(0, Math.Min(maxRps, rps));
                    }
                    if (dir != 0) {
                        angle += dir * rps * 2 * Math.PI * dt;
                        sx = (int)Math.Round(bx + (potX + potR * Math.Cos(angle)) * scale);
                        sy = (int)Math.Round(by + (potY + potR * Math.Sin(angle)) * scale);
                        W.SetCursorPos(sx, sy);
                    }
                    bool want = dir != 0 && stirring;
                    if (want && !down) { W.mouse_event(LEFTDOWN, 0, 0, 0, UIntPtr.Zero); down = true; }
                    if (!want && down) { W.mouse_event(LEFTUP, 0, 0, 0, UIntPtr.Zero); down = false; }

                    if (now >= nextTick) {
                        nextTick = Math.Max(nextTick + 1.0 / 30, now);
                        if (stirring && dir != 0 && scale > 0) {
                            int tx = (int)Math.Floor((sx - bx) / scale);
                            int ty = (int)Math.Floor((sy - by) / scale);
                            Model.Step(tx, ty, down, dir);
                        }
                    }
                }
                Thread.Sleep(1);
            }
        } finally {
            lock (L) { if (down) { W.mouse_event(LEFTUP, 0, 0, 0, UIntPtr.Zero); down = false; } }
            timeEndPeriod(1);
        }
    }
}
"@

[void][W]::SetProcessDPIAware()

# Finds the DeSmuME or melonDS window via process name (presumed, didnt test on melon)
function Find-Emu {
    $p = Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessName -match $EMU_PATTERN -and $_.MainWindowHandle -ne [IntPtr]::Zero } |
        Select-Object -First 1
    if ($p) { return @{ Hwnd = $p.MainWindowHandle; Name = $p.ProcessName } }
    return $null
}

function Get-Screens($emu) {
    $r = New-Object PRect
    if (-not [W]::GetClientRect($emu.Hwnd, [ref]$r)) { return $null }
    $origin = New-Object PPoint
    [void][W]::ClientToScreen($emu.Hwnd, [ref]$origin)

    $dpi = 96
    try { $d = [W]::GetDpiForWindow($emu.Hwnd); if ($d -gt 0) { $dpi = $d } } catch {}

    $top = $EXTRA_TOP_PX
    if ($emu.Name -match 'melon') { $top += [math]::Round($MELON_MENU_PX * $dpi / 96) }

    $w = $r.R - $r.L
    $h = $r.B - $r.T - $top
    if ($w -le 0 -or $h -le 0) { return $null }

    if ($script:LAYOUT -eq 'horizontal') {
        # top screen on the left, touch screen on the right for horizontal gamers
        $totalW = 512 + $SCREEN_GAP
        $s = [math]::Min($w / $totalW, $h / 192.0)
        $tx = $origin.X + ($w - $totalW * $s) / 2
        $ty = $origin.Y + $top + ($h - 192 * $s) / 2
        return @{ TX = $tx; TY = $ty; BX = $tx + (256 + $SCREEN_GAP) * $s; BY = $ty; S = $s }
    }

    # top screen above, touch screen below like the superior way lmao
    $totalH = 384 + $SCREEN_GAP
    $s = [math]::Min($w / 256.0, $h / $totalH)
    $tx = $origin.X + ($w - 256 * $s) / 2
    $ty = $origin.Y + $top + ($h - $totalH * $s) / 2
    return @{ TX = $tx; TY = $ty; BX = $tx; BY = $ty + (192 + $SCREEN_GAP) * $s; S = $s }
}

# Returns 1 for clockwise (green), -1 for counterclockwise (blue), 0 for no arrow
function Read-Arrow($scr) {
    $c = [W]::ScanArrow($scr.BX, $scr.BY, $scr.S, $POT_X, $POT_Y, $ARROW_RADIUS, $ARROW_STEP, $CENTER_RADIUS, $SECTOR_MIN, $ARROW_INNER)
    $dir = 0
    if ($c[3] -gt $CENTER_MAX) { }
    elseif ($c[4] -lt $ARROW_SECTORS) { }
    elseif ($c[1] -ge $ARROW_MIN -and $c[1] -gt 2 * $c[0]) { $dir = 1 }
    elseif ($c[0] -ge $ARROW_MIN -and $c[0] -gt 2 * $c[1]) { $dir = -1 }
    return $dir
}

$prevKeys = @{}
function Hit($vk) {
    $down = ([W]::GetAsyncKeyState($vk) -band 0x8000) -ne 0
    $was = $prevKeys[$vk] -eq $true
    $prevKeys[$vk] = $down
    return ($down -and -not $was)
}

$emu = $null
$direction = 0
$auto = $false
$previewUntil = 0.0
$lastSearch = -10.0
$lastCheck = 0.0
$sightings = New-Object System.Collections.Generic.List[object]

$sw = [Diagnostics.Stopwatch]::StartNew()

# Stir starter/handler/directions/stuff
function Start-Dir($d) {
    $name = if ($d -eq 1) { 'Clockwise' } else { 'Counterclockwise' }
    if ($script:direction -eq 0) {
        [Stirrer]::ResetModel()
        Write-Host ("{0}: cooking started! holding batter speed at {1}" -f $name, $AUTO_TARGET)
    } else {
        Write-Host ("{0} (batter speed {1})" -f $name, [Stirrer]::Model.V)
    }
    $script:direction = $d
}

Write-Host @"

  POFFIN STIRRER by 7decibel :) <3
  Controls work while the EMULATOR is the window being focused on.
  KEEP THE EMULATOR AT 100% SPEED AND WINDOW UNCOVERED.

  Controls:

    '   Turn stirrer on / off. It starts stirring when it sees
        the first arrow and follows it. Press ' again to stop.
    ;   preview the stir circle without clicking, just as a sanity check
    M   toggle screen layout: vertical (top/bottom) or horizontal (bot screen on right)

  Click out of the emulator to stop at any time.
  Close this window to quit.

"@
Write-Host "Screen layout: $LAYOUT (press M to toggle)"
Write-Host "Looking for DeSmuME or melonDS..."

[Stirrer]::Start()
try {
    while ($true) {
        $now = $sw.Elapsed.TotalSeconds

        if ($emu -eq $null -or -not [W]::IsWindow($emu.Hwnd)) {
            if ($emu -ne $null) { Write-Host "Emulator window closed."; $emu = $null; $direction = 0; $auto = $false }
            if ($now - $lastSearch -gt 1.0) {
                $lastSearch = $now
                $emu = Find-Emu
                if ($emu) { Write-Host "Found $($emu.Name)." }
            }
        }

        $focused = $emu -ne $null -and ([W]::GetForegroundWindow() -eq $emu.Hwnd)
        if ($focused -and (Hit $VK_LAYOUT)) {
            $LAYOUT = if ($LAYOUT -eq 'horizontal') { 'vertical' } else { 'horizontal' }
            if ($direction -ne 0) { $direction = 0; $auto = $false; Write-Host "Stopped stirring." }
            Write-Host "Layout: $LAYOUT"
        }
        $scr = $null
        if ($focused) { $scr = Get-Screens $emu }

        if ($focused -and $scr -ne $null) {
            if (Hit $VK_PREVIEW) {
                $direction = 0; $auto = $false; $previewUntil = $now + 1.5
                Write-Host "Preview (no click)"
            }

            if (Hit $VK_AUTO) {
                if ($auto) {
                    $auto = $false; $direction = 0
                    Write-Host "Auto mode OFF."
                } else {
                    $auto = $true; $direction = 0; $sightings.Clear()
                    Write-Host "Auto mode ON: waiting for the arrow (press ' again to stop)"
                }
            }

            if ($auto -and ($now - $lastCheck) -ge $CHECK_EVERY) {
                $lastCheck = $now
                $match = Read-Arrow $scr
                if ($direction -eq 0) {
                    if ($match -ne 0) { $sightings.Add(@($now, $match)) }
                    while ($sightings.Count -gt 0 -and ($now - $sightings[0][0]) -gt $ARROW_WINDOW) { $sightings.RemoveAt(0) }
                    $cw = @($sightings | Where-Object { $_[1] -eq 1 }).Count
                    $ccw = @($sightings | Where-Object { $_[1] -eq -1 }).Count
                    if ($cw -ge $ARROW_HITS -and $ccw -eq 0) { $sightings.Clear(); Start-Dir 1 }
                    elseif ($ccw -ge $ARROW_HITS -and $cw -eq 0) { $sightings.Clear(); Start-Dir -1 }
                }
                elseif ($match -ne 0 -and $direction -ne $match) { Start-Dir $match }
            }
        } elseif ($direction -ne 0) {
            $direction = 0
            $auto = $false
            Write-Host "Emulator lost focus, stopped."
        }

        $previewing = $now -lt $previewUntil
        if ($scr -ne $null -and ($direction -ne 0 -or $previewing)) {
            [Stirrer]::SetGeometry($scr.BX, $scr.BY, $scr.S, $POT_X, $POT_Y, $POT_RADIUS)
            if ($direction -eq 0) { [Stirrer]::Preview() }
            else { [Stirrer]::Stir($direction, $AUTO_TARGET, $AUTO_GAIN, $AUTO_MAX_RPS) }
        } else {
            [Stirrer]::Off()
        }

        Start-Sleep -Milliseconds 5
    }
}
finally {
    [Stirrer]::Stop()
}
