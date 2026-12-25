param([string]$App, [string]$Out)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class W {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public struct R { public int L, T, Rt, B; }
}
'@
[W]::SetProcessDPIAware() | Out-Null
$log = [Collections.Generic.List[string]]::new()
function Say($m) { Write-Host $m; $log.Add($m) }
function Check($n, $ok, $note = '') { Say ("{0} {1} {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $n, $note) }
function Shot($name) {
  $b = [Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = [Drawing.Bitmap]::new($b.Width, $b.Height); $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $bmp.Save("$Out\$name.png"); $g.Dispose(); $bmp.Dispose()
}
function Rect { $r = [W+R]::new(); [W]::GetWindowRect($script:h, [ref]$r) | Out-Null; $r }
function Move-To($x, $y) { [W]::SetCursorPos($x, $y) | Out-Null; Start-Sleep -Milliseconds 120 }
function Down { [W]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 40 }
function Up { [W]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 40 }
function Click($x, $y) { Move-To $x $y; Down; Up; Start-Sleep -Milliseconds 700 }
$exe = Join-Path $App 'node_modules\electron\dist\electron.exe'
$env:LUOT_DATA_DIR = Join-Path $env:RUNNER_TEMP 'ui-data'
$env:LUOT_SKIP_SETUP = '1'; $env:LUOT_TRANSLATOR = 'mock'
foreach ($mode in 'native', 'custom') {
  Say "== che do $mode"
  if ($mode -eq 'custom') { $env:LUOT_CAPTION = 'custom' } else { Remove-Item Env:LUOT_CAPTION -ErrorAction SilentlyContinue }
  Remove-Item $env:LUOT_DATA_DIR -Recurse -Force -ErrorAction SilentlyContinue
  $p = Start-Process $exe -ArgumentList "`"$App`"" -WorkingDirectory $App -PassThru -RedirectStandardOutput "$Out\$mode.out.txt" -RedirectStandardError "$Out\$mode.err.txt"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt 40) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 300 }
  $script:h = $p.MainWindowHandle
  if ($h -eq 0) { Check "$mode mo cua so" $false; continue }
  Start-Sleep 5; [W]::ShowWindow($h, 9) | Out-Null; [W]::SetForegroundWindow($h) | Out-Null; Start-Sleep 1
  $r = Rect; Say "khung $($r.L),$($r.T) $($r.Rt - $r.L)x$($r.B - $r.T)"; Shot "$mode-1-thuong"
  $sx = [int](($r.L + $r.Rt) / 2) + 100; $sy = $r.T + 18
  # keo bang vung trong tren hang tab
  Move-To $sx $sy; Down; for ($i = 1; $i -le 8; $i++) { Move-To ($sx + $i * 6) ($sy + $i * 5) }; Up; Start-Sleep -Milliseconds 500
  $r2 = Rect; Check "$mode keo cua so" (($r2.L - $r.L) -gt 20 -and ($r2.T - $r.T) -gt 15) "dich $($r2.L - $r.L),$($r2.T - $r.T)"
  # bam dup vung trong: phong to
  Move-To ($sx + 48) ($sy + 40); Down; Up; Down; Up; Start-Sleep 1
  Check "$mode bam dup phong to" ([W]::IsZoomed($h)); Shot "$mode-2-phong-to"
  $r = Rect; $right = [Math]::Min($r.Rt, [Windows.Forms.SystemInformation]::VirtualScreen.Width); $top = [Math]::Max($r.T, 0) + 14
  Move-To ($right - 69) $top; Start-Sleep -Milliseconds 700; Shot "$mode-3-re-nut-phong-to"
  Click ($right - 69) $top; Check "$mode nut khoi phuc" (-not [W]::IsZoomed($h))
  $r = Rect; Click ($r.Rt - 69 - 8) ($r.T + 18); Check "$mode nut phong to" ([W]::IsZoomed($h)); [W]::ShowWindow($h, 9) | Out-Null; Start-Sleep 1
  # menu ba cham + nut the moi
  $r = Rect; Click ($r.Rt - 30) ($r.T + 62); Start-Sleep -Milliseconds 500; Shot "$mode-4-menu"; [Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 400
  [Windows.Forms.SendKeys]::SendWait('^t'); Start-Sleep 1; [Windows.Forms.SendKeys]::SendWait('^t'); Start-Sleep 1; [Windows.Forms.SendKeys]::SendWait('^l'); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('nav'); Start-Sleep 1; Shot "$mode-5-ba-the-go-dia-chi"; [Windows.Forms.SendKeys]::SendWait('{ESC}{ESC}')
  # thu nho roi dong bang nut that
  $r = Rect; Click ($r.Rt - 115 - 8) ($r.T + 18); Check "$mode nut thu nho" ([W]::IsIconic($h)); [W]::ShowWindow($h, 9) | Out-Null; Start-Sleep 1; [W]::SetForegroundWindow($h) | Out-Null
  # mo lan hai: khong sinh cua so moi
  $p2 = Start-Process $exe -ArgumentList "`"$App`"" -WorkingDirectory $App -PassThru; Check "$mode mo lan hai tu thoat" ($p2.WaitForExit(15000))
  $r = Rect; Click ($r.Rt - 23 - 8) ($r.T + 18); Check "$mode nut dong" ($p.WaitForExit(15000))
  if (-not $p.HasExited) { taskkill /PID $p.Id /T /F | Out-Null }
}
foreach ($sc in 'look', 'page', 'popup', 'dautrang', 'sleep', 'baomat') {
  Say "== autotest $sc"
  $env:LUOT_DATA_DIR = Join-Path $env:RUNNER_TEMP "at-$sc"; $env:LUOT_AUTOTEST = '1'; $env:LUOT_AUTOTEST_SCENARIO = $sc; $env:LUOT_AUTOTEST_OUT = "$Out\at-$sc"
  $env:LUOT_ENGINE_URL = 'http://127.0.0.1:1'; $env:LUOT_TOKEN = 'test'; Remove-Item Env:LUOT_CAPTION -ErrorAction SilentlyContinue
  $p = Start-Process $exe -ArgumentList "`"$App`"" -WorkingDirectory $App -PassThru -RedirectStandardOutput "$Out\at-$sc.txt" -RedirectStandardError "$Out\at-$sc.err.txt"
  if (-not $p.WaitForExit(420000)) { taskkill /PID $p.Id /T /F | Out-Null; Check "$sc xong trong 7 phut" $false }
  $lines = @(Get-Content "$Out\at-$sc.txt" -Encoding utf8) + @(Get-Content "$Out\at-$sc.err.txt" -Encoding utf8)
  $lines | Where-Object { $_ -match '\] FAIL|XONG|uncaughtException|\[autotest\]|\] \d+/\d+ ' } | ForEach-Object { Say $_ }
  # Phai co dong tong ket va khong co loi nem ra: chet giua chung ma van xanh la da tung bo lot loi that (0.4.2 nhap)
  Check "$sc co dong tong ket" ([bool]($lines -match "^\[autotest-$sc\].*\d+/\d+ "))
  Check "$sc khong co loi nem ra" (-not ($lines -match 'uncaughtException|unhandledRejection|^\[autotest\] l'))
}
$log | Set-Content "$Out\ket-qua.txt"
$bad = @($log | Where-Object { $_ -match '(^|\] )FAIL' })
if ($bad.Count) { Write-Host "::error::$($bad.Count) muc FAIL"; exit 1 }
