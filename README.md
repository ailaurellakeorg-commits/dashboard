# Laurel Lake Executive Dashboard

A Flutter Web dashboard for census, labor, and expense.

The app contains no mock data. Only the Labor section has a data source today:
the employee directory and the exported time cards (see below). Overview,
Census, and Expense show a placeholder until their data pipelines exist.

The date range (default: the last 14 days) is shared by every section, and
future dates are disabled. The vertically scrollable calendar supports preset
months and custom ranges. The Labor view filters its metrics, chart, time
entries, and employee-by-day matrix by that range. Both matrix and chart use
pinned headers and lazy two-dimensional scrolling for large ranges.
## Run locally

```bash
flutter run -d chrome
```

For the Labor directory in Flutter debug mode, the Python server must also be
running. Point the debug app at it with:

```powershell
flutter run -d chrome --dart-define=LABOR_API_BASE_URL=http://localhost:8080
```

## Host on the local network

Build the web app, then install the server task from an elevated PowerShell in
the project directory:

```powershell
winget install --id Python.Python.3.13 --exact --scope user
flutter build web --release
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\install_lan_server.ps1
```

The task uses Python's standard library and starts the server at Windows boot
as `SYSTEM`, even when no user is signed in. Other devices on the local subnet
can open `http://<this-machine's-LAN-IP>:8080`. The server has no authentication
or HTTPS and exposes dashboard data to clients that can reach it; do not expose
it to the public internet. The task runs code from this project as `SYSTEM`, so
protect the project and Python installation from untrusted modifications.

To deploy an updated dashboard, rebuild the web bundle:

```powershell
flutter build web --release
```

The server will serve the new files immediately; restart the browser page to
load the updated app. The startup task remains installed across rebuilds.

## Labor directory data

The Python server reads `DeptMaster.csv` and `Employees.csv` from `DATA_DIR` in
the project-root `.env` file. Copy `.env.example` to `.env` and change the path
if needed; without a setting, the server uses `C:\DATA`. The setting is read
when the Labor directory is requested. The CSVs stay local and are not part of
the repository.

Employee pay subtitles use `Location_Code` as the amount, as configured for
this dashboard: `HOURLY` is shown per hour, and `SALARY`/`SALN80` as salary.
Employee-by-day cells show hours from the exported time cards; labor cost is
not available. The directory endpoint serves
employee names and these interpreted amounts to clients that can access the
server, so keep it on a trusted local network.

## Attendance export automation

Install Playwright and its Chromium browser once:

```powershell
python -m pip install -r scripts/requirements-attendance.txt
python -m playwright install chromium
```

Run both exports sequentially:

```powershell
python scripts/attendance_export.py
```

After both exports complete, the visible Chromium window stays open so you can
review the Yesterday report. Close that window when done; the temporary browser
session is then discarded. Pass `--close-when-done` to close automatically, or
`--headless` to run without a window and close automatically.

Put the portal credentials in `scripts/time_tracker_credentials.txt` using
`login=...` and `password=...` lines. That file is ignored by Git and is read
without printing its values. Each run opens visible Chromium in a fresh,
temporary browser context, signs in from that file, waits at least five seconds
after navigation and period changes (plus three seconds after every click),
then exports `Previous Period` followed
by `Yesterday` from `Time Card Summary (Previous)`. It names the first XML
`previous_period_from_YYMMDD_to_YYMMDD_at_YYYYMMDDHHMMSS.xml`; the second is
`yesterday_YYMMDD_at_YYYYMMDDHHMMSS.xml`. Date codes come from the report's
displayed range, and timestamps are local export times. It saves both under
`%USERPROFILE%\Downloads\AttendanceExports` and copies them to
`C:\DATA\time_tracker`, creating that directory if needed. It then opens
`Reporting > Job Hours` and downloads `Previous Period` and `Yesterday` as
`job_hours_previous_from_YYYYMMDD_to_YYYYMMDD_at_YYYYMMDDHHMMSS.xml` and
`job_hours_yesterday_YYYYMMDD_at_YYYYMMDDHHMMSS.xml`, moving them directly into
`C:\DATA\time_tracker`. Set
`ATTENDANCE_EXPORT_DIR` or pass `--download-dir` to change the download folder;
set `ATTENDANCE_ARCHIVE_DIR` or pass `--archive-dir` to change the archive
folder. The temporary browser context is closed after both exports, discarding
its cookies, cache, and storage; only the ignored credentials file and exported
reports remain on disk. The credentials file is plaintext, so protect it and
rotate any password previously shared in chat.

### Time entries in the web app

In the Labor section, the server endpoint `/api/time-tracking` reads
`DATA_DIR\time_tracker`, keeps the newest
`yesterday_<YYMMDD>_at_<timestamp>.xml` file for each report day (the
`previous_*` pay-period files are ignored), and returns all of those days. The
app shows the days inside the selected date range: metrics, a daily hours chart,
a department-hours pie chart, and the employee-by-day matrix. Days without an
export show as missing. Employee codes
missing from `Employees.csv` are listed under "Not in employee directory".

The endpoint also returns `periods`: the newest
`previous_period_from_<YYMMDD>_to_<YYMMDD>_at_<timestamp>.xml` for each pay
period. Those files hold one aggregated row per employee, with no daily
entries. The **Per day / Per period** switch in the Labor header chooses
between the two. Per period replaces the date range button with one chip per
pay period; select any number of them (the newest starts selected) and each
becomes a matrix column, so periods can be compared side by side, with total
hours over the pay-code breakdown (for example `RG1 20.0 + PTO 3.0`). The daily
chart is hidden. In per-day mode the date picker lists the available pay
periods next to the month shortcuts.

### Job Hours in the web app

The `/api/job-hours` endpoint reads the newest
`job_hours_yesterday_YYYYMMDD_at_<timestamp>.xml` per report day and
`job_hours_previous_from_YYYYMMDD_to_YYYYMMDD_at_<timestamp>.xml` per period.
The Job Hours tab has a separate **Per day / Per period** switch. Per day shows
a daily total-and-Job-Code chart, a Job-Code distribution pie, and a Job-Code by
day matrix with pay-code breakdowns. Per period supports selecting multiple
periods to compare in the chart and matrix.

## Census export automation

```powershell
python scripts/census_export.py
```

Put the PointClickCare login in `scripts/census_credentials.txt` using the same
`login=...` / `password=...` format; the file is ignored by Git. The script
opens visible Chromium in a fresh temporary context, completes the two-step
sign-in, opens `ADMIN > Reports > Detailed Census`, checks only
`Summary By Payer (by Day)` under `Show These Sections`, runs the report, and
reads the report tab into JSON. It selects the current month and year and checks
the generated report's period before saving. It pauses three seconds after every
click. The
file is named `YYYYMMDDHHMMSS.json` and saved to `C:\DATA\census` (creating the
folder if needed); set `CENSUS_OUTPUT_DIR` or pass `--output-dir` to change it,
pass `--keep-open` to leave Chromium open after saving, or pass `--headless` to
run without a window. `--keep-open` and `--headless` cannot be combined.

### Census in the web app

The server endpoint `/api/census` reads `DATA_DIR\census`, keeps the newest
export for each month (the month comes from the report's `period`, such as
"Monthly Census - Ending October 2026"), and returns the residents in house per
payer per day. The Census section filters those days by its own date range
and shows average, peak, lowest and latest census, a daily chart (total plus the
payers ticked in the matrix), and a payer-by-day matrix. The range is separate
from Labor's and opens on the current calendar month through today. Days with
no export, or after the export date, show as missing.

The `/api/facility-census` endpoint also reads `DATA_DIR\ExpAdmitBase.csv` for
AL and IL. Their initially collapsed room tables show level of care above payer
type; the facility checkboxes add daily resident census to the chart. An
admission includes its start date and excludes its discharge date; an open
admission is treated as active through the file's last-modified date. Days after
that date are unavailable; file creation time is ignored. Room rows show each unit,
while total census counts distinct active profiles, including multiple residents
sharing a unit.

Daily PPD appears in the Total Census row where same-day census and Job Hours
data are available. SNF PPD is `(RN Floor Nurse + LPN Charge Nurse +
CNA/Nursing Asst-SNF hours) / SNF census`. AL and IL PPD use
`(CNA/Nursing Asst-AL + Medication Aide - Certified + LPN - Assisted Living
hours) / facility census`. A missing daily snapshot or zero census displays PPD
as unavailable. The file does not establish historical changes in care or payer,
and its room list contains only units present in the export.

## Scheduled exports

Run the installer from an elevated PowerShell using the Windows account that
installed Playwright:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\install_exports_task.ps1
```

This registers one Windows Scheduled Task that runs `scripts/run_exports.py`
every 6 hours. The runner executes the attendance export and then the census
export, one after the other, both in headless mode. A failure or timeout in one
does not stop the other, and the task reports failure if either failed. The
installer starts an export immediately; subsequent runs use the `SYSTEM`
account and do not require a signed-in user. It captures the current user's
Playwright browser directory and attendance download directory for the task.
The machine must be running, and the task skips a start if the previous run is
still going and stops a run after an hour. Re-running the installer replaces
the task. The attendance export only retrieves Yesterday and Previous Period;
missed daily reports are not automatically backfilled. Each exporter writes its
output, start/end timestamps, duration, and exit status to a separate file under
`C:\DATA\logs`, named `attendance_export_YYYYMMDDHHMMSS.log` or
`census_export_YYYYMMDDHHMMSS.log`. Each run also writes
`export_session_YYYYMMDDHHMMSS.log`, which lists the scripts run, links their
log filenames, and records each result and the overall session status. Each run
deletes its own export and session log files last modified more than one calendar
month ago; unrelated files are left untouched. Cleanup results are recorded in
the session log. Because the task runs project code as `SYSTEM`, protect the
project, Python installation, and browser files from untrusted modifications.

## Project structure

- `lib/config` — color and typography theme
- `lib/models` — view models
- `lib/repositories` — HTTP clients for the directory and time-tracking endpoints
- `lib/ui` — responsive screens, BLoC events/states, and reusable visuals
