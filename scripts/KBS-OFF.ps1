# KBS-OFF.ps1 - detach KeyboardSplitter's kernel drivers on this machine.
#
# Portable: every path is resolved relative to this script's own folder.
#
# What it changes:
#   HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-...}\UpperFilters  -> kbdclass
#   HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-...}\UpperFilters  -> mouclass
#   services keyboard / mouse                                              -> disabled
#   ScpVBus driver package and its ROOT\SYSTEM node                        -> removed
# A boot is required for the filters to actually detach.

param([switch]$Relaunched, [switch]$NonInteractive)
$ErrorActionPreference = 'SilentlyContinue'

$root   = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $root 'logs'
$bkDir  = Join-Path $root 'backups'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir ('off-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
function L($m){ ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss.fff'), $m) | Out-File -FilePath $log -Append -Encoding utf8 }
function Say($m, $c = 'Gray'){ Write-Host $m -ForegroundColor $c; L $m }
function Pause2($msg){ if(-not $NonInteractive){ Read-Host $msg } }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $isAdmin){
  if($Relaunched){
    Write-Host ""
    Write-Host "Still not elevated after relaunch - aborting instead of looping." -ForegroundColor Red
    Write-Host "Right-click the .cmd and choose 'Run as administrator'." -ForegroundColor Yellow
    Write-Host ""
    Pause2 "Press Enter to close"
    exit 1
  }
  $sys = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
  $silent = ($sys.EnableLUA -eq 0) -or ($sys.ConsentPromptBehaviorAdmin -eq 0)
  if($silent){ Write-Host "Elevating (this machine auto-elevates, no prompt expected)..." -ForegroundColor Yellow }
  else       { Write-Host "Requesting administrator rights - click Yes on the UAC prompt..." -ForegroundColor Yellow }
  $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File', $PSCommandPath, '-Relaunched')
  if($NonInteractive){ $psArgs += '-NonInteractive' }
  try {
    Start-Process powershell.exe -Verb RunAs -ArgumentList $psArgs -ErrorAction Stop
  } catch {
    Write-Host ""
    Write-Host "Elevation was refused or failed:" -ForegroundColor Red
    Write-Host ("  " + $_.Exception.Message) -ForegroundColor Red
    Write-Host "Right-click the .cmd and choose 'Run as administrator'." -ForegroundColor Yellow
    Write-Host ""
    Pause2 "Press Enter to close"
    exit 1
  }
  Start-Sleep -Milliseconds 900
  exit
}

Write-Host ""
Write-Host "=== KeyboardSplitter drivers: OFF ===" -ForegroundColor Cyan
Write-Host "Detaches the Interception filters and removes ScpVBus." -ForegroundColor Gray
Write-Host ""
Say ("elevated=true  root=" + $root) 'DarkGray'

$psKB = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}'
$psMS = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-E325-11CE-BFC1-08002BE10318}'

# ---- backup ----
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bdir = Join-Path $bkDir $stamp
New-Item -ItemType Directory -Force -Path $bdir | Out-Null
Say "--- backup"
foreach($k in 'HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}','HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-E325-11CE-BFC1-08002BE10318}','HKLM\SYSTEM\CurrentControlSet\Services\keyboard','HKLM\SYSTEM\CurrentControlSet\Services\mouse','HKLM\SYSTEM\CurrentControlSet\Services\ScpVBus'){
  $f = Join-Path $bdir (($k -replace '[\\{}]','_') + '.reg')
  [void](reg export "$k" "$f" /y 2>&1)
  Say ("    " + (Split-Path $k -Leaf) + " saved=" + (Test-Path $f))
}

# ---- filters ----
Say "--- detach class filters"
$kbBefore = ((Get-ItemProperty $psKB).UpperFilters -join ',')
$msBefore = ((Get-ItemProperty $psMS).UpperFilters -join ',')
Say ("    were: Keyboard=" + $kbBefore + " | Mouse=" + $msBefore)
$kb = @((Get-ItemProperty $psKB).UpperFilters) | Where-Object { $_ -and $_ -ne 'keyboard' }
$ms = @((Get-ItemProperty $psMS).UpperFilters) | Where-Object { $_ -and $_ -ne 'mouse' }
if(-not $kb){ $kb = @('kbdclass') }
if(-not $ms){ $ms = @('mouclass') }
Set-ItemProperty -Path $psKB -Name UpperFilters -Value $kb -Type MultiString
Set-ItemProperty -Path $psMS -Name UpperFilters -Value $ms -Type MultiString
Say ("    now: Keyboard=" + ($kb -join ',') + " | Mouse=" + ($ms -join ','))

# ---- services ----
Say "--- disable Interception services"
foreach($s in 'keyboard','mouse'){
  $sv = Get-Service $s -ErrorAction SilentlyContinue
  if(-not $sv){ Say ("    " + $s + ": not present (skipped)"); continue }
  $o = sc.exe config $s start= disabled 2>&1 | Out-String
  Say ("    " + $s + ": " + (($o -replace '\s+',' ').Trim()))
}

# ---- scpvbus package ----
Say "--- remove ScpVBus package"
$pub = $null
foreach($b in ((pnputil /enum-drivers 2>&1 | Out-String) -split "(?m)^\s*$")){
  if(($b -match 'Original Name:\s*scpvbus\.inf') -and ($b -match 'Published Name:\s*(oem\d+\.inf)')){ $pub = $matches[1] }
}
if($pub){
  $o = pnputil /delete-driver $pub /uninstall 2>&1 | Out-String
  Say ("    " + $pub + ": " + (($o -replace '\s+',' ').Trim()))
} else { Say "    package already absent" }

# ---- verify ----
Start-Sleep -Milliseconds 400
$kbNow = ((Get-ItemProperty $psKB).UpperFilters -join ',')
$msNow = ((Get-ItemProperty $psMS).UpperFilters -join ',')
$tKb = (Get-Service keyboard -ErrorAction SilentlyContinue).StartType
$tMs = (Get-Service mouse -ErrorAction SilentlyContinue).StartType
$pkgNow = $false
foreach($b in ((pnputil /enum-drivers 2>&1 | Out-String) -split "(?m)^\s*$")){ if($b -match 'scpvbus\.inf'){ $pkgNow = $true } }

Write-Host ""
Write-Host "=== RESULT ===" -ForegroundColor Cyan
$fail = 0
function Chk($label, $ok, $detail){
  if($ok){ Write-Host ("  [ OK ] " + $label + "   " + $detail) -ForegroundColor Green }
  else   { Write-Host ("  [FAIL] " + $label + "   " + $detail) -ForegroundColor Red; $script:fail++ }
  L (("  [" + $(if($ok){'OK'}else{'FAIL'}) + "] " + $label + "   " + $detail))
}
Chk "Keyboard filter detached" ($kbNow -eq 'kbdclass') $kbNow
Chk "Mouse filter detached" ($msNow -eq 'mouclass') $msNow
Chk "Interception services disabled" ((($tKb -eq 'Disabled') -or -not $tKb) -and (($tMs -eq 'Disabled') -or -not $tMs)) ("keyboard=" + $tKb + " mouse=" + $tMs)
Chk "ScpVBus package removed" (-not $pkgNow) ("present=" + $pkgNow)

Write-Host ""
if($fail -eq 0){
  Write-Host "DONE - configured for a clean input path." -ForegroundColor Green
  Write-Host "The filters detach on the next boot. A normal shutdown is enough - no extra restart needed." -ForegroundColor Yellow
  Write-Host "(A live device restart does NOT re-read the class filter list - verified.)" -ForegroundColor DarkGray
} else {
  Write-Host ("DONE WITH " + $fail + " FAILURE(S) - see log.") -ForegroundColor Red
}
Write-Host ("Log:     " + $log) -ForegroundColor DarkGray
Write-Host ("Backup:  " + $bdir) -ForegroundColor DarkGray
Write-Host ""

if(-not $NonInteractive){
  $ans = Read-Host "Press Enter to close, or type R then Enter to restart now"
  if($ans -eq 'r' -or $ans -eq 'R'){
    Write-Host "Restarting in 5 seconds..." -ForegroundColor Yellow
    shutdown.exe /r /t 5 /c "KBS drivers OFF - restart to apply"
  }
}
