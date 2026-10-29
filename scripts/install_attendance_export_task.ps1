$ErrorActionPreference = 'Stop'

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$exportScript = Join-Path $PSScriptRoot 'attendance_export.py'
$pythonCommand = Get-Command python -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
$python = if ($pythonCommand) { $pythonCommand.Source } else { Join-Path $env:LocalAppData 'Programs\Python\Python313\python.exe' }

if (-not (Test-Path $python)) {
    throw "Python was not found at $python. Install Python 3.13 or ensure python.exe is on PATH."
}
if (-not (Test-Path (Join-Path $PSScriptRoot 'time_tracker_credentials.txt'))) {
    throw 'scripts\time_tracker_credentials.txt is missing; the scheduled export cannot sign in without it.'
}

$taskName = 'Attendance Export Every 6 Hours'
$user = "$env:USERDOMAIN\$env:USERNAME"
# --close-when-done: the default waits for a person to close Chromium, which would hang an unattended run.
$action = New-ScheduledTaskAction -Execute $python -Argument "-u `"$exportScript`" --close-when-done" -WorkingDirectory $projectRoot
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 6) -RepetitionDuration (New-TimeSpan -Days 3650)
# Visible Chromium needs a desktop, so the task runs only while this user is signed in.
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Exports Previous Period and Yesterday time cards from Attendance on Demand every 6 hours.' -Force | Out-Null
Write-Output "Task '$taskName' installed; it runs every 6 hours while $user is signed in."
