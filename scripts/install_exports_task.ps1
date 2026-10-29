$ErrorActionPreference = 'Stop'

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$runner = Join-Path $PSScriptRoot 'run_exports.py'
$pythonCommand = Get-Command python -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
$python = if ($pythonCommand) { $pythonCommand.Source } else { Join-Path $env:LocalAppData 'Programs\Python\Python313\python.exe' }

if (-not (Test-Path $python)) {
    throw "Python was not found at $python. Install Python 3.13 or ensure python.exe is on PATH."
}
foreach ($credentials in 'time_tracker_credentials.txt', 'census_credentials.txt') {
    if (-not (Test-Path (Join-Path $PSScriptRoot $credentials))) {
        throw "scripts\$credentials is missing; the scheduled exports cannot sign in without it."
    }
}

$taskName = 'Attendance and Census Exports Every 6 Hours'
$user = "$env:USERDOMAIN\$env:USERNAME"
$action = New-ScheduledTaskAction -Execute $python -Argument "-u `"$runner`"" -WorkingDirectory $projectRoot
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 6) -RepetitionDuration (New-TimeSpan -Days 3650)
# Visible Chromium needs a desktop, so the task runs only while this user is signed in.
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

# Replaces the earlier attendance-only task so nothing runs twice.
Unregister-ScheduledTask -TaskName 'Attendance Export Every 6 Hours' -Confirm:$false -ErrorAction SilentlyContinue

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Runs the attendance export, then the census export, every 6 hours.' -Force | Out-Null
Write-Output "Task '$taskName' installed; it runs both exports one after the other every 6 hours while $user is signed in."
