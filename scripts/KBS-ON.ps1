# KBS-ON.ps1 - re-attach KeyboardSplitter's kernel drivers on this machine.
#
# Portable: every path is resolved relative to this script's own folder.
# Requires: the machine has run KeyboardSplitter at least once, so that
#           keyboard.sys / mouse.sys and their services already exist.
#
# What it changes:
#   HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-...}\UpperFilters  -> keyboard,kbdclass
#   HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-...}\UpperFilters  -> mouse,mouclass
#   services keyboard / mouse / ScpVBus                                     -> demand start
#   ScpVBus driver package                                                  -> restored from .\drivers\scpvbus
# A reboot is required for the filters to attach.

param([switch]$Relaunched, [switch]$NonInteractive)
$ErrorActionPreference = 'SilentlyContinue'

$root   = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $root 'logs'
$bkDir  = Join-Path $root 'backups'
$drvDir = Join-Path $root 'drivers'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir ('on-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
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
Write-Host "=== KeyboardSplitter drivers: ON ===" -ForegroundColor Cyan
Write-Host "Re-attaches the Interception filters and restores ScpVBus." -ForegroundColor Gray
Write-Host ""
Say ("elevated=true  root=" + $root) 'DarkGray'

$psKB = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}'
$psMS = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96F-E325-11CE-BFC1-08002BE10318}'

# ---- precondition: KBS must have run here before ----
$needFiles = @('C:\Windows\System32\drivers\keyboard.sys','C:\Windows\System32\drivers\mouse.sys')
$missingFiles = $needFiles | Where-Object { -not (Test-Path $_) }
$missingSvc = @()
foreach($s in 'keyboard','mouse'){ if(-not (Get-Service $s -ErrorAction SilentlyContinue)){ $missingSvc += $s } }
if($missingFiles -or $missingSvc.Count -gt 0){
  Say "--- PRECONDITION FAILED" 'Red'
  if($missingFiles){ Say ("    missing driver files: " + ($missingFiles -join ', ')) 'Red' }
  if($missingSvc.Count -gt 0){ Say ("    missing services: " + ($missingSvc -join ', ')) 'Red' }
  Say "This tool only toggles drivers that KeyboardSplitter already installed." 'Yellow'
  Say "Run KeyboardSplitter once on this machine, close it, then run this script." 'Yellow'
  Write-Host ""
  Read-Host "Press Enter to close"
  exit 1
}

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
Say "--- attach class filters (filter first, then class driver)"
$kb = @((Get-ItemProperty $psKB).UpperFilters) | Where-Object { $_ -and $_ -ne 'keyboard' }
if($kb -notcontains 'kbdclass'){ $kb = $kb + 'kbdclass' }
Set-ItemProperty -Path $psKB -Name UpperFilters -Value (@('keyboard') + $kb) -Type MultiString
$ms = @((Get-ItemProperty $psMS).UpperFilters) | Where-Object { $_ -and $_ -ne 'mouse' }
if($ms -notcontains 'mouclass'){ $ms = $ms + 'mouclass' }
Set-ItemProperty -Path $psMS -Name UpperFilters -Value (@('mouse') + $ms) -Type MultiString
Say ("    Keyboard -> " + ((Get-ItemProperty $psKB).UpperFilters -join ','))
Say ("    Mouse    -> " + ((Get-ItemProperty $psMS).UpperFilters -join ','))

# ---- services ----
Say "--- services to demand start"
foreach($s in 'keyboard','mouse','ScpVBus'){
  $sv = Get-Service $s -ErrorAction SilentlyContinue
  if(-not $sv){ Say ("    " + $s + ": not present (skipped)"); continue }
  $o = sc.exe config $s start= demand 2>&1 | Out-String
  Say ("    " + $s + ": " + (($o -replace '\s+',' ').Trim()))
}

# ---- scpvbus package ----
Say "--- ScpVBus package"
$pkg = $false
foreach($b in ((pnputil /enum-drivers 2>&1 | Out-String) -split "(?m)^\s*$")){ if($b -match 'scpvbus\.inf'){ $pkg = $true } }
if($pkg){
  Say "    already present"
} else {
  $inf = Join-Path $drvDir 'scpvbus\scpvbus.inf'
  if(Test-Path $inf){
    $o = pnputil /add-driver "$inf" /install 2>&1 | Out-String
    Say ("    installed from bundled copy: " + (($o -replace '\s+',' ').Trim()))
  } else {
    Say ("    missing and no bundled copy at " + $inf) 'Red'
    Say "    KeyboardSplitter will reinstall it itself when you launch it." 'Yellow'
  }
}

Say "--- ScpVBus device nodes"
$scpCands = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'Scp' }
$nodes = @()
foreach($c in $scpCands){
  $s = (Get-PnpDeviceProperty -InstanceId $c.InstanceId -KeyName 'DEVPKEY_Device_Service' -ErrorAction SilentlyContinue).Data
  if($s -eq 'ScpVBus'){ $nodes += $c }
}
if($nodes.Count -eq 0){ Say "    no device node yet (KeyboardSplitter creates one when it launches)" }
foreach($n in $nodes){ Say ("    " + $n.Status + "  problem=" + $n.Problem + "  " + $n.InstanceId) }
foreach($n in @($nodes | Where-Object { $_.Status -ne 'OK' })){
  [void](pnputil /restart-device "$($n.InstanceId)" 2>&1 | Out-String)
  Start-Sleep -Milliseconds 900
  $again = Get-PnpDevice -InstanceId $n.InstanceId -ErrorAction SilentlyContinue
  if($again -and $again.Status -eq 'OK'){
    Say ("    recovered: " + $n.InstanceId)
  } else {
    $o = pnputil /remove-device "$($n.InstanceId)" 2>&1 | Out-String
    Say ("    removed failed duplicate node: " + $n.InstanceId + " :: " + (($o -replace '\s+',' ').Trim()))
  }
}

# ---- verify ----
Start-Sleep -Milliseconds 400
$kbNow = ((Get-ItemProperty $psKB).UpperFilters -join ',')
$msNow = ((Get-ItemProperty $psMS).UpperFilters -join ',')
$tKb = (Get-Service keyboard -ErrorAction SilentlyContinue).StartType
$tMs = (Get-Service mouse -ErrorAction SilentlyContinue).StartType
$pkgNow = $false
foreach($b in ((pnputil /enum-drivers 2>&1 | Out-String) -split "(?m)^\s*$")){ if($b -match 'scpvbus\.inf'){ $pkgNow = $true } }
$nodesNow = @()
foreach($c in (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'Scp' })){
  $s2 = (Get-PnpDeviceProperty -InstanceId $c.InstanceId -KeyName 'DEVPKEY_Device_Service' -ErrorAction SilentlyContinue).Data
  if($s2 -eq 'ScpVBus'){ $nodesNow += $c }
}
$okNodes = @($nodesNow | Where-Object { $_.Status -eq 'OK' })

Write-Host ""
Write-Host "=== RESULT ===" -ForegroundColor Cyan
$fail = 0
function Chk($label, $ok, $detail){
  if($ok){ Write-Host ("  [ OK ] " + $label + "   " + $detail) -ForegroundColor Green }
  else   { Write-Host ("  [FAIL] " + $label + "   " + $detail) -ForegroundColor Red; $script:fail++ }
  L (("  [" + $(if($ok){'OK'}else{'FAIL'}) + "] " + $label + "   " + $detail))
}
Chk "Keyboard filter attached" (($kbNow -match 'keyboard') -and ($kbNow -match 'kbdclass')) $kbNow
Chk "Mouse filter attached" (($msNow -match 'mouse') -and ($msNow -match 'mouclass')) $msNow
Chk "Interception services demand" (($tKb -eq 'Manual') -and ($tMs -eq 'Manual')) ("keyboard=" + $tKb + " mouse=" + $tMs)
Chk "ScpVBus package present" $pkgNow ("present=" + $pkgNow)
$nodePass = ($nodesNow.Count -eq 0) -or ($okNodes.Count -gt 0)
$nodeDetail = "ok=" + $okNodes.Count + " total=" + @($nodesNow).Count
if($nodesNow.Count -eq 0){ $nodeDetail = $nodeDetail + " (none yet - KeyboardSplitter creates it on launch)" }
Chk "ScpVBus device node" $nodePass $nodeDetail

Write-Host ""
Write-Host "Now RESTART the machine (or shut down and start again), then open KeyboardSplitter." -ForegroundColor Yellow
if($fail -gt 0){
  Write-Host "Some checks failed - the ScpVBus node in particular usually only comes up clean on the" -ForegroundColor Yellow
  Write-Host "next boot. If KeyboardSplitter says 'no input devices', run this script again after rebooting." -ForegroundColor Yellow
}
Write-Host ("Log:     " + $log) -ForegroundColor DarkGray
Write-Host ("Backup:  " + $bdir) -ForegroundColor DarkGray
Write-Host ""

if(-not $NonInteractive){
  $ans = Read-Host "Press Enter to close, or type R then Enter to restart now"
  if($ans -eq 'r' -or $ans -eq 'R'){
    Write-Host "Restarting in 5 seconds..." -ForegroundColor Yellow
    shutdown.exe /r /t 5 /c "KBS drivers ON - restart to apply"
  }
}
