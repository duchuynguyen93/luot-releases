# Thu tren Windows that: (A) cai de len app dang chay; (B) ban da phat hanh truoc do tu cap nhat len ban vua build.
param([Parameter(Mandatory)][string]$New, [Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$work = Join-Path $env:RUNNER_TEMP 'install-test'
New-Item -ItemType Directory -Force $work | Out-Null

function Wait-Until([scriptblock]$Cond, [int]$Seconds, [string]$What) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt $Seconds) { if (& $Cond) { Write-Host "OK  $What ($([int]$sw.Elapsed.TotalSeconds)s)"; return }; Start-Sleep -Milliseconds 700 }
  Get-Process | Where-Object { $_.Path -like '*Luot*' } | Format-Table Id, Name, Path | Out-String | Write-Host
  throw "HET GIO: $What"
}
function Install([string]$Exe, [string[]]$More = @()) {
  $p = Start-Process $Exe -ArgumentList (@('/S') + $More) -PassThru
  if (-not $p.WaitForExit(180000)) { throw "cai $Exe qua 3 phut" }
  if ($p.ExitCode -ne 0) { throw "cai $Exe exit $($p.ExitCode)" }
}
function Exe { (Get-ChildItem "$env:LOCALAPPDATA\Programs" -Recurse -Filter Luot.exe -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
function Ver { $e = Exe; if ($e) { (Get-Item $e).VersionInfo.ProductVersion -replace '^(\d+\.\d+\.\d+).*', '$1' } }
function Inside { $d = Split-Path (Exe); @(Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith($d + '\') }) }
function Stop-All { Inside | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 2 }

Write-Host '== A. cai moi, chay app + engine, roi cai de'
Install $New
if ((Ver) -ne $Version) { throw "version sau khi cai: $(Ver)" }
Write-Host "cai vao: $(Split-Path (Exe))"
$env:LUOT_DATA_DIR = Join-Path $work 'dataA'
$env:LUOT_MODELS_DIR = Join-Path $env:TEMP 'luot-smoke\models'
$env:LUOT_TRANSLATOR = 'mock'
Start-Process (Exe) -RedirectStandardOutput "$work\a.out" -RedirectStandardError "$work\a.err"
Wait-Until { @(Inside | Where-Object Name -eq 'engine').Count -gt 0 } 90 'engine.exe dang chay'
$old = @(Inside).Id
Install $New @('--updated', '--force-run')
Wait-Until { @(Inside | Where-Object { $_.Id -in $old }).Count -eq 0 } 30 'tien trinh cu da tat het'
Wait-Until { @(Inside | Where-Object Name -eq 'Luot').Count -gt 0 } 60 'app tu mo lai'
Stop-All
Remove-Item Env:LUOT_TRANSLATOR

Write-Host '== B. ban truoc tu cap nhat'
$prev = gh release list --exclude-drafts --limit 20 --json tagName -q '.[].tagName' | Where-Object { $_ -ne "v$Version" } | Select-Object -First 1
if (-not $prev) { Write-Host 'chua co ban phat hanh nao truoc do, bo qua B'; exit 0 }
gh release download $prev -p Luot-Setup.exe -D "$work\prev" --clobber
Install "$work\prev\Luot-Setup.exe"
Write-Host "da cai ban cu $(Ver)"
if ("v$(Ver)" -ne $prev) { throw 'khong ha duoc ve ban cu' }
Remove-Item "$env:LOCALAPPDATA\luot-app-updater" -Recurse -Force -ErrorAction SilentlyContinue
$env:LUOT_DATA_DIR = Join-Path $work 'dataB'
New-Item -ItemType Directory -Force "$env:LUOT_DATA_DIR\app" | Out-Null
'{"setupDone":true,"llm":{"provider":"ollama"}}' | Set-Content -Encoding ascii "$env:LUOT_DATA_DIR\app\settings.json"
$srv = Start-Process python -ArgumentList '-m', 'http.server', '48123', '--bind', '127.0.0.1', '--directory', "`"$(Split-Path $New)`"" -PassThru -WindowStyle Hidden
try {
  $env:LUOT_UPDATE_URL = 'http://127.0.0.1:48123/'
  $app = Start-Process (Exe) -PassThru -RedirectStandardOutput "$work\b.out" -RedirectStandardError "$work\b.err"
  $want = (Get-FileHash $New).Hash
  Wait-Until { $f = Get-ChildItem "$env:LOCALAPPDATA\*-updater\pending" -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1; $f -and $f.Name -notlike 'temp*' -and (Get-FileHash $f.FullName -ErrorAction SilentlyContinue).Hash -eq $want } 150 'app tu tai ban moi'
  Start-Sleep 5
  taskkill /PID $app.Id | Out-Host   # dong binh thuong (WM_CLOSE), nhu bam X
  Wait-Until { (Ver) -eq $Version } 150 "tu cai len $Version khi dong app"
} catch {
  Get-Content "$work\b.out", "$work\b.err" -Tail 60 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'updater|rror' } | Out-Host
  throw
} finally {
  Stop-Process $srv -Force -ErrorAction SilentlyContinue
}
Stop-All
Write-Host 'TU CAP NHAT OK'
