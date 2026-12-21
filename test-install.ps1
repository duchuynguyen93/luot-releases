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

# Mo ban dang cai voi $Feed, cho no tu tai xong ban moi, dong app nhu nguoi dung bam X, roi cho $Done dung.
function Test-SelfUpdate([string]$Name, [string]$Feed, [scriptblock]$Done) {
  Remove-Item "$env:LOCALAPPDATA\*-updater" -Recurse -Force -ErrorAction SilentlyContinue
  $env:LUOT_DATA_DIR = Join-Path $work "data$Name"
  New-Item -ItemType Directory -Force "$env:LUOT_DATA_DIR\app" | Out-Null
  '{"setupDone":true,"llm":{"provider":"ollama"}}' | Set-Content -Encoding ascii "$env:LUOT_DATA_DIR\app\settings.json"
  $srv = Start-Process python -ArgumentList '-m', 'http.server', '48123', '--bind', '127.0.0.1', '--directory', "`"$Feed`"" -PassThru -WindowStyle Hidden
  try {
    $env:LUOT_UPDATE_URL = 'http://127.0.0.1:48123/'
    $app = Start-Process (Exe) -PassThru -RedirectStandardOutput "$work\$Name.out" -RedirectStandardError "$work\$Name.err"
    $want = (Get-FileHash $New).Hash
    Wait-Until { $f = Get-ChildItem "$env:LOCALAPPDATA\*-updater\pending" -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1; $f -and $f.Name -notlike 'temp*' -and (Get-FileHash $f.FullName -ErrorAction SilentlyContinue).Hash -eq $want } 120 "[$Name] app tu tai ban moi"
    Start-Sleep 5
    taskkill /PID $app.Id | Out-Host   # dong binh thuong (WM_CLOSE), nhu bam X
    Wait-Until $Done 120 "[$Name] tu cai khi dong app"
  } catch {
    Get-Content "$work\$Name.out", "$work\$Name.err" -Tail 60 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'updater|rror' } | Out-Host
    throw
  } finally {
    Remove-Item Env:LUOT_UPDATE_URL -ErrorAction SilentlyContinue
    Stop-Process $srv -Force -ErrorAction SilentlyContinue
  }
  Start-Sleep 3
  Stop-All
}

Write-Host '== B. ban vua build phai tu cap nhat duoc (feed gia 99.0.0, cung file cai)'
$feed = Join-Path $work 'feed99'
New-Item -ItemType Directory -Force $feed | Out-Null
Copy-Item $New $feed
(Get-Content "$(Split-Path $New)\latest.yml" -Raw) -replace "(?m)^version: .*$", 'version: 99.0.0' | Set-Content -Encoding utf8NoBOM "$feed\latest.yml"
# Bo cai xoa sach thu muc cu truoc khi chep file moi: file danh dau bien mat = da that su cai lai.
$mark = Join-Path (Split-Path (Exe)) 'danh-dau-cu.txt'
'cu' | Set-Content $mark
Test-SelfUpdate 'B' $feed { -not (Test-Path $mark) -and (Ver) -eq $Version }

Write-Host '== C. nguon cap nhat mac dinh (GitHub) doc duoc'
$env:LUOT_DATA_DIR = Join-Path $work 'dataB'
Start-Process (Exe) -RedirectStandardOutput "$work\C.out" -RedirectStandardError "$work\C.err"
try { Wait-Until { Select-String -Path "$work\C.out" -Pattern '\[updater\].*(is not available|Found version)' -Quiet } 60 '[C] kiem tra ban moi tren GitHub' }
catch { Get-Content "$work\C.out" -Tail 40 | Where-Object { $_ -match 'updater' } | Out-Host; throw }
Stop-All

Write-Host '== D. ban da phat hanh truoc do tu cap nhat len ban nay'
$prev = gh release list --exclude-drafts --limit 20 --json tagName -q '.[].tagName' | Where-Object { $_ -ne "v$Version" } | Select-Object -First 1
if (-not $prev -or $prev -eq 'v0.2.0') { Write-Host "bo qua D (ban truoc: $prev; 0.2.0 hong phan cap nhat)"; exit 0 }
gh release download $prev -p Luot-Setup.exe -D "$work\prev" --clobber
Install "$work\prev\Luot-Setup.exe"
if ("v$(Ver)" -ne $prev) { throw "khong ha duoc ve ban cu, dang la $(Ver)" }
Test-SelfUpdate 'D' (Split-Path $New) { (Ver) -eq $Version }
Write-Host 'TU CAP NHAT OK'
