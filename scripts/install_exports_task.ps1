$ErrorActionPreference = 'Stop'

if (-not ([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this installer from an elevated PowerShell window using the account that installed Playwright.'
}

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$runner = Join-Path $PSScriptRoot 'run_exports.py'
$pythonCommand = Get-Command python -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
$python = if ($pythonCommand) { $pythonCommand.Source } else { Join-Path $env:LocalAppData 'Programs\Python\Python313\python.exe' }
$browserDir = if ($env:PLAYWRIGHT_BROWSERS_PATH) { $env:PLAYWRIGHT_BROWSERS_PATH } else { Join-Path $env:LocalAppData 'ms-playwright' }
$downloadDir = if ($env:ATTENDANCE_EXPORT_DIR) { $env:ATTENDANCE_EXPORT_DIR } else { Join-Path $env:USERPROFILE 'Downloads\AttendanceExports' }

if (-not (Test-Path $python)) {
    throw "Python was not found at $python. Install Python 3.13 or ensure python.exe is on PATH."
}
if (-not (Test-Path $browserDir -PathType Container)) {
    throw "Playwright browser directory not found at $browserDir. Install Chromium for Playwright first."
}
foreach ($credentials in 'time_tracker_credentials.txt', 'census_credentials.txt') {
    if (-not (Test-Path (Join-Path $PSScriptRoot $credentials))) {
        throw "scripts\$credentials is missing; the scheduled exports cannot sign in without it."
    }
}

$taskName = 'Attendance and Census Exports Every 6 Hours'
$existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($null -ne $existingTask -and $existingTask.State -eq 'Running') {
    throw 'The export task is currently running. Wait for it to finish before reinstalling.'
}
$action = New-ScheduledTaskAction -Execute $python -Argument "-u `"$runner`" --browser-dir `"$browserDir`" --download-dir `"$downloadDir`"" -WorkingDirectory $projectRoot
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddHours(6) -RepetitionInterval (New-TimeSpan -Hours 6) -RepetitionDuration (New-TimeSpan -Days 3650)
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

# Replaces the earlier attendance-only task so nothing runs twice.
Unregister-ScheduledTask -TaskName 'Attendance Export Every 6 Hours' -Confirm:$false -ErrorAction SilentlyContinue

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Runs the attendance export, then the census export, every 6 hours.' -Force | Out-Null
Start-ScheduledTask -TaskName $taskName
Write-Output "Task '$taskName' installed and started; it runs both exports every 6 hours as SYSTEM."
