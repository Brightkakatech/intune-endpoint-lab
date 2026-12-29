<#
.SYNOPSIS
    Lab test only: stops and disables the Windows Update service, so remediation
    R01 has a real problem to detect and fix.

.DESCRIPTION
    Deployed once as an Intune platform script (SYSTEM, 64-bit) to the pilot
    device. It simulates configuration drift, such as an app or a local admin
    turning the update service off. R01 should detect the disabled service on
    its next hourly run and set it back.

    Never assign this outside a test group.
    Log: C:\ProgramData\BrightKaka\Logs\Break-WindowsUpdateService.log
#>
$logDir = 'C:\ProgramData\BrightKaka\Logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$log = Join-Path $logDir 'Break-WindowsUpdateService.log'
function Write-Log([string]$Message) { "$(Get-Date -Format 's') $Message" | Add-Content -Path $log }

try {
    $svc = Get-Service -Name wuauserv -ErrorAction Stop
    Write-Log "Before: Status=$($svc.Status) StartType=$($svc.StartType)"
    Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue
    Set-Service -Name wuauserv -StartupType Disabled -ErrorAction Stop
    $svc = Get-Service -Name wuauserv
    Write-Log "After: Status=$($svc.Status) StartType=$($svc.StartType). Waiting for R01."
    exit 0
}
catch {
    Write-Log "Error: $($_.Exception.Message)"
    exit 1
}
