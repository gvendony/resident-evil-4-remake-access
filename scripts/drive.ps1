# Development helper: brings the game to the front, presses keys, takes a
# screenshot. Used to explore a level the way a sighted player would, so the
# mod's navigation can be checked against what is on screen.
# Actions: "hold:W:1500" holds a key for 1500 ms, "tap:F3" taps a key,
# "down:RCtrl" / "up:RCtrl" press and release (aim while shooting),
# "wait:500" waits. Keys: W A S D Left Right Up Down End F3 F4 F6 F7 F8 Space Enter E Q R Shift RCtrl RShift.
param(
    [string]$Actions = "",   # space separated, e.g. "hold:W:1500 tap:F3"
    [string]$Shot = "$env:TEMP\re4_drive.png",
    [double]$Scale = 0.5
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
if (-not ("Drive" -as [type])) {
Add-Type @'
using System; using System.Runtime.InteropServices;
public class Drive {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit, Size = 40)] public struct INPUT { [FieldOffset(0)] public uint type; [FieldOffset(8)] public KEYBDINPUT ki; }
  public static void Key(ushort vk, bool down, bool extended) {
    var i = new INPUT[1];
    i[0].type = 1;
    i[0].ki.wVk = vk;
    i[0].ki.wScan = (ushort)MapVirtualKey(vk, 0);
    i[0].ki.dwFlags = 8u | (down ? 0u : 2u) | (extended ? 1u : 0u);
    SendInput(1, i, Marshal.SizeOf(typeof(INPUT)));
  }
}
'@
}
[Drive]::SetProcessDPIAware() | Out-Null
$vk = @{ Back=0x08; Backspace=0x08; C=0x43; X=0x58; Y=0x59; N=0x4E; O=0x4F; H=0x48; L=0x4C; K=0x4B; J=0x4A; I=0x49; Tab=0x09; Escape=0x1B; F1=0x70; F2=0x71; F5=0x74; F9=0x78; F10=0x79; F11=0x7A; PageUp=0x21; PageDown=0x22; Home=0x24; Delete=0x2E; Comma=0xBC; Period=0xBE; W=0x57; A=0x41; S=0x53; D=0x44; E=0x45; Q=0x51; R=0x52; Left=0x25; Up=0x26; Right=0x27; Down=0x28;
         End=0x23; F3=0x72; F4=0x73; F6=0x75; F7=0x76; F8=0x77; Space=0x20; Enter=0x0D; Shift=0xA0;
         RCtrl=0xA3; RShift=0xA1 }
# Every letter and digit by its own name (A..Z, D0..D9 for the number row).
foreach ($c in [char[]]"ABCDEFGHIJKLMNOPQRSTUVWXYZ") { if (-not $vk.ContainsKey([string]$c)) { $vk[[string]$c] = [int][char]$c } }
foreach ($d in 0..9) { $vk["D$d"] = 0x30 + $d }
foreach ($f in 1..12) { $vk["F$f"] = 0x6F + $f }
$ext = @('Left','Up','Right','Down','End','RCtrl','Home','Delete','PageUp','PageDown')

$p = Get-Process re4, re4demo -ErrorAction SilentlyContinue | Select-Object -First 1
$h = $p.MainWindowHandle
# A key event lets this process take the foreground. F24 (0x87) does nothing in
# Windows, the game or NVDA; a lone Alt tap activated the window's system menu.
$fg0 = ([Drive]::GetForegroundWindow() -eq $h)
if (-not $fg0) {
    [Drive]::keybd_event(0x87, 0, 0, [UIntPtr]::Zero); [Drive]::keybd_event(0x87, 0, 2, [UIntPtr]::Zero)
    [Drive]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 400
}
$fg = ([Drive]::GetForegroundWindow() -eq $h)

foreach ($a in ($Actions -split '\s+' | Where-Object { $_ })) {
    $parts = $a.Split(':')
    switch ($parts[0]) {
        'hold' { $k = $parts[1]; if (-not $vk.ContainsKey($k)) { Write-Output "unknown key $k"; break } [Drive]::Key($vk[$k], $true, $ext -contains $k); Start-Sleep -Milliseconds ([int]$parts[2]); [Drive]::Key($vk[$k], $false, $ext -contains $k) }
        'tap'  { $k = $parts[1]; if (-not $vk.ContainsKey($k)) { Write-Output "unknown key $k"; break } [Drive]::Key($vk[$k], $true, $ext -contains $k); Start-Sleep -Milliseconds 80; [Drive]::Key($vk[$k], $false, $ext -contains $k) }
        'down' { $k = $parts[1]; [Drive]::Key($vk[$k], $true, $ext -contains $k) }
        'up'   { $k = $parts[1]; [Drive]::Key($vk[$k], $false, $ext -contains $k) }
        'wait' { Start-Sleep -Milliseconds ([int]$parts[1]) }
    }
    Start-Sleep -Milliseconds 150
}
Start-Sleep -Milliseconds 300
$r = New-Object Drive+RECT; [Drive]::GetWindowRect($h, [ref]$r) | Out-Null
$w = $r.R - $r.L; $hh = $r.B - $r.T
$bmp = New-Object System.Drawing.Bitmap $w, $hh
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($r.L, $r.T, 0, 0, (New-Object System.Drawing.Size $w, $hh))
$small = New-Object System.Drawing.Bitmap $bmp, ([int]($w * $Scale)), ([int]($hh * $Scale))
$small.Save($Shot, [System.Drawing.Imaging.ImageFormat]::Png)
"foreground=$fg shot=$Shot"
