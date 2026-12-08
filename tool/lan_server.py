import csv
import json
import os
import re
import xml.etree.ElementTree as ET
from collections import defaultdict
from datetime import datetime, timedelta
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

PORT = 8080
PROJECT_ROOT = Path(__file__).resolve().parents[1]
SPREADSHEET_NS = "{urn:schemas-microsoft-com:office:spreadsheet}"
YESTERDAY_EXPORT = re.compile(r"^yesterday_(\d{6})_at_(\d{14})\.xml$")
PERIOD_EXPORT = re.compile(r"^previous_period_from_(\d{6})_to_(\d{6})_at_(\d{14})\.xml$")
JOB_HOURS_YESTERDAY_EXPORT = re.compile(r"^job_hours_yesterday_(\d{8})_at_(\d{14})\.xml$")
JOB_HOURS_PERIOD_EXPORT = re.compile(
    r"^job_hours_previous_from_(\d{8})_to_(\d{8})_at_(\d{14})\.xml$"
)
CENSUS_PERIOD = re.compile(r"Ending\s+(?P<month>[A-Za-z]+)\s+(?P<year>\d{4})")
MONTH_NUMBERS = {
    name: number
    for number, name in enumerate(
        [
            "january", "february", "march", "april", "may", "june",
            "july", "august", "september", "october", "november", "december",
        ],
        start=1,
    )
}
EMPLOYEE_LABEL = re.compile(r"^(?P<last>[^,]+),\s*(?P<first>.*?)\s*,\s*(?P<code>[^,\s]+)$")


def _load_data_directory():
    env_path = PROJECT_ROOT / ".env"
    file_settings = {}
    if env_path.is_file():
        for line in env_path.read_text(encoding="utf-8-sig").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            value = value.strip().strip("\"'")
            file_settings[key.strip()] = value

    return Path(os.environ.get("DATA_DIR", file_settings.get("DATA_DIR", r"C:\DATA"))).expanduser()


def _read_csv(path, required_columns):
    with path.open("r", encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        missing = set(required_columns) - set(reader.fieldnames or ())
        if missing:
            raise ValueError(f"{path.name} is missing columns: {', '.join(sorted(missing))}")
        return [
            {key: (value or "").strip() for key, value in row.items() if key is not None}
            for row in reader
        ]


def load_labor_directory(data_dir):
    data_dir = Path(data_dir)
    departments = _read_csv(
        data_dir / "DeptMaster.csv",
        ("Department_Code", "Description", "CodeType"),
    )
    employees = _read_csv(
        data_dir / "Employees.csv",
        (
            "Employee_Code",
            "Employee_Last_Name",
            "Employee_First_Name",
            "Department_Code",
            "Wage_Type",
            "Location_Code",
            "Pay_Rule",
        ),
    )

    employee_department_codes = {row["Department_Code"] for row in employees}
    department_names = {
        row["Department_Code"]: row["Description"]
        for row in departments
        if row["CodeType"].upper() == "E"
        and row["Department_Code"] in employee_department_codes
    }

    grouped_employees = {code: [] for code in department_names}
    for row in employees:
        department_code = row["Department_Code"]
        if department_code not in grouped_employees:
            department_names[department_code] = f"Department {department_code}"
            grouped_employees[department_code] = []

        pay_rule = row["Pay_Rule"].upper()
        if pay_rule == "HOURLY":
            rate_type = "hourly"
        elif pay_rule in {"SALARY", "SALN80"}:
            rate_type = "salary"
        else:
            rate_type = None

        try:
            rate_amount = float(row["Location_Code"]) if rate_type else None
        except ValueError:
            rate_amount = None

        grouped_employees[department_code].append(
            {
                "code": row["Employee_Code"],
                "name": " ".join(
                    part
                    for part in (
                        row["Employee_First_Name"],
                        row["Employee_Initial"],
                        row["Employee_Last_Name"],
                    )
                    if part
                ),
                "rateType": rate_type if rate_amount is not None else None,
                "rateAmount": rate_amount,
                "payRule": row["Pay_Rule"],
            }
        )

    return [
        {
            "code": code,
            "name": department_names[code],
            "employees": sorted(group, key=lambda employee: employee["name"].casefold()),
        }
        for code, group in sorted(
            grouped_employees.items(),
            key=lambda entry: (department_names[entry[0]].casefold(), entry[0]),
        )
    ]


def _latest_exports(time_tracker_dir, glob, pattern):
    """Map each export's date codes to its newest (export stamp, path)."""
    latest = {}
    for path in Path(time_tracker_dir).glob(glob):
        match = pattern.match(path.name)
        if match:
            # The export timestamp orders snapshots; the same day or period repeats across them.
            *date_codes, stamp = match.groups()
            key = tuple(date_codes)
            if key not in latest or stamp > latest[key][0]:
                latest[key] = (stamp, path)
    return latest


def _spreadsheet_row_values(row):
    values, index = [], 0
    for cell in row.findall(f"{SPREADSHEET_NS}Cell"):
        explicit_index = cell.get(f"{SPREADSHEET_NS}Index")
        if explicit_index:
            index = int(explicit_index) - 1
        values.extend([""] * (index - len(values)))
        data = cell.find(f"{SPREADSHEET_NS}Data")
        values.append((data.text or "").strip() if data is not None else "")
        index += 1
    return values


def _hours(value):
    try:
        return float(value)
    except ValueError:
        return None


def _iso_date(code):
    return datetime.strptime(code, "%y%m%d").date().isoformat()


def _iso_full_date(code):
    return datetime.strptime(code, "%Y%m%d").date().isoformat()


def load_time_tracking(data_dir):
    time_tracker_dir = Path(data_dir) / "time_tracker"
    days = _latest_exports(time_tracker_dir, "yesterday_*_at_*.xml", YESTERDAY_EXPORT)
    periods = _latest_exports(time_tracker_dir, "previous_period_from_*_at_*.xml", PERIOD_EXPORT)
    if not days and not periods:
        raise FileNotFoundError(f"No time tracker exports found in {time_tracker_dir}")
    return {
        "days": [
            {**_parse_time_card(path, stamp), "reportDate": _iso_date(day_code)}
            for (day_code,), (stamp, path) in sorted(days.items())
        ],
        "periods": [
            {
                **_parse_time_card(path, stamp),
                "startDate": _iso_date(start_code),
                "endDate": _iso_date(end_code),
            }
            for (start_code, end_code), (stamp, path) in sorted(periods.items())
        ],
    }


def load_job_hours(data_dir):
    time_tracker_dir = Path(data_dir) / "time_tracker"
    days = _latest_exports(
        time_tracker_dir,
        "job_hours_yesterday_*_at_*.xml",
        JOB_HOURS_YESTERDAY_EXPORT,
    )
    periods = _latest_exports(
        time_tracker_dir,
        "job_hours_previous_from_*_at_*.xml",
        JOB_HOURS_PERIOD_EXPORT,
    )
    if not days and not periods:
        raise FileNotFoundError(f"No Job Hours exports found in {time_tracker_dir}")
    return {
        "days": [
            {**_parse_job_hours(path, stamp), "reportDate": _iso_full_date(day_code)}
            for (day_code,), (stamp, path) in sorted(days.items())
        ],
        "periods": [
            {
                **_parse_job_hours(path, stamp),
                "startDate": _iso_full_date(start_code),
                "endDate": _iso_full_date(end_code),
            }
            for (start_code, end_code), (stamp, path) in sorted(periods.items())
        ],
    }


def _parse_job_hours(path, exported_stamp):
    rows = ET.parse(path).getroot().findall(f".//{SPREADSHEET_NS}Table/{SPREADSHEET_NS}Row")
    if not rows:
        raise ValueError(f"{path.name} contains no rows")

    header = _spreadsheet_row_values(rows[0])
    if len(header) < 3 or header[0].lower() != "job code":
        raise ValueError(f"{path.name} does not look like a Job Hours export")
    pay_codes = [code.strip() for code in header[1:-1]]

    entries, totals = [], {}
    for row in rows[1:]:
        values = _spreadsheet_row_values(row)
        if not values or not values[0]:
            continue
        hours = {}
        for code, value in zip(pay_codes, values[1:-1]):
            amount = _hours(value)
            if amount:
                hours[code] = amount
        total_hours = _hours(values[-1]) if len(values) > 1 else None
        if total_hours is None:
            total_hours = sum(hours.values())

        if values[0].lower() == "totals":
            totals = {"byPayCode": hours, "totalHours": total_hours}
            continue
        entries.append(
            {"jobCode": values[0], "hours": hours, "totalHours": total_hours}
        )

    return {
        "sourceFile": path.name,
        "exportedAt": datetime.strptime(exported_stamp, "%Y%m%d%H%M%S").isoformat(),
        "payCodes": pay_codes,
        "totals": totals,
        "entries": entries,
    }


def _parse_time_card(path, exported_stamp):
    rows = ET.parse(path).getroot().findall(f".//{SPREADSHEET_NS}Table/{SPREADSHEET_NS}Row")
    if not rows:
        raise ValueError(f"{path.name} contains no rows")

    header = _spreadsheet_row_values(rows[0])
    if len(header) < 3 or header[0].lower() != "employee":
        raise ValueError(f"{path.name} does not look like a time card export")
    pay_codes = [code.strip() for code in header[1:-1]]

    entries, totals = [], {}
    for row in rows[1:]:
        values = _spreadsheet_row_values(row)
        if not values or not values[0]:
            continue
        hours = {}
        for code, value in zip(pay_codes, values[1:-1]):
            amount = _hours(value)
            if amount:
                hours[code] = amount
        total_hours = _hours(values[-1]) if len(values) > 1 else None
        if total_hours is None:
            total_hours = sum(hours.values())

        if values[0].lower() == "totals":
            totals = {"byPayCode": hours, "totalHours": total_hours}
            continue
        label = EMPLOYEE_LABEL.match(values[0])
        if label is None:
            continue
        entries.append(
            {
                "employeeCode": label.group("code"),
                "name": f"{label.group('first').strip()} {label.group('last').strip()}".strip(),
                "hours": hours,
                "totalHours": total_hours,
            }
        )

    return {
        "sourceFile": path.name,
        "exportedAt": datetime.strptime(exported_stamp, "%Y%m%d%H%M%S").isoformat(),
        "payCodes": pay_codes,
        "totals": totals,
        "entries": entries,
    }


def load_census(data_dir):
    """Newest Detailed Census export for every month, oldest month first."""
    latest = {}
    for path in (Path(data_dir) / "census").glob("*.json"):
        try:
            report = json.loads(path.read_text(encoding="utf-8"))
            match = CENSUS_PERIOD.search(report["period"])
            month = MONTH_NUMBERS[match.group("month").lower()]
            key = (int(match.group("year")), month)
            # File names are YYYYMMDDHHMMSS export timestamps, so the larger name is newer.
            if key not in latest or path.name > latest[key][0].name:
                latest[key] = (path, report)
        except (OSError, ValueError, KeyError, AttributeError):
            continue
    if not latest:
        raise FileNotFoundError(f"No census exports found in {Path(data_dir) / 'census'}")

    months = []
    for (year, month), (path, report) in sorted(latest.items()):
        days = report["days"]
        months.append(
            {
                "year": year,
                "month": month,
                "sourceFile": path.name,
                "extractedAt": report["extracted_at"],
                "facility": report.get("facility", ""),
                "days": days,
                "payers": [
                    {
                        "name": payer["name"],
                        "code": payer["code"],
                        "type": payer.get("type", ""),
                        "daily": payer["daily"],
                    }
                    for payer in report["payers"]
                ],
                "totalDaily": report["totals"]["total_days"]["daily"],
            }
        )
    return {"months": months}


def load_facility_census(data_dir):
    path = Path(data_dir) / "ExpAdmitBase.csv"
    rows = _read_csv(
        path,
        (
            "Facility_Type", "Unit_Number", "AdmissionDate", "DischargeDate",
            "Level_of_Care", "Payor_Type", "Profile_ID",
        ),
    )
    as_of_date = datetime.fromtimestamp(path.stat().st_mtime).date()
    facilities = {"AL": {}, "IL": {}}
    resident_intervals = {"AL": defaultdict(list), "IL": defaultdict(list)}
    for row in rows:
        facility = row["Facility_Type"].upper()
        unit = row["Unit_Number"]
        if facility not in facilities or not row["AdmissionDate"]:
            continue
        admission = datetime.strptime(row["AdmissionDate"], "%m/%d/%Y").date()
        discharge = (
            datetime.strptime(row["DischargeDate"], "%m/%d/%Y").date()
            if row["DischargeDate"] else None
        )
        if discharge is not None and discharge < admission:
            raise ValueError(f"Discharge precedes admission for {facility} unit {unit}")
        if unit:
            facilities[facility].setdefault(unit, []).append(
                {
                    "admissionDate": admission.isoformat(),
                    "dischargeDate": discharge.isoformat() if discharge else None,
                    "levelOfCare": row["Level_of_Care"],
                    "payerType": row["Payor_Type"],
                }
            )
        interval_end = min(discharge or (as_of_date + timedelta(days=1)), as_of_date + timedelta(days=1))
        if admission <= as_of_date and interval_end > admission:
            resident_intervals[facility][row["Profile_ID"]].append((admission, interval_end))

    daily_census = {"AL": {}, "IL": {}}
    for facility, residents in resident_intervals.items():
        events = defaultdict(int)
        first_date = as_of_date
        for intervals in residents.values():
            merged = []
            for start, end in sorted(intervals):
                if merged and start <= merged[-1][1]:
                    merged[-1] = (merged[-1][0], max(merged[-1][1], end))
                else:
                    merged.append((start, end))
            for start, end in merged:
                first_date = min(first_date, start)
                events[start] += 1
                events[end] -= 1
        census = 0
        day = first_date
        while day <= as_of_date:
            census += events[day]
            daily_census[facility][day.isoformat()] = census
            day += timedelta(days=1)

    return {
        "asOfDate": as_of_date.isoformat(),
        "facilities": [
            {
                "type": facility,
                "dailyCensus": daily_census[facility],
                "units": [
                    {"number": unit, "stays": stays}
                    for unit, stays in sorted(units.items())
                ],
            }
            for facility, units in facilities.items()
        ],
    }


API_ROUTES = {
    "/api/labor-directory": load_labor_directory,
    "/api/time-tracking": load_time_tracking,
    "/api/job-hours": load_job_hours,
    "/api/census": load_census,
    "/api/facility-census": load_facility_census,
}


class NoCacheHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        if urlsplit(self.path).path.startswith("/api/"):
            origin = self.headers.get("Origin")
            if origin and urlsplit(origin).hostname in {"localhost", "127.0.0.1", "::1"}:
                self.send_header("Access-Control-Allow-Origin", origin)
                self.send_header("Vary", "Origin")
                self.send_header("Access-Control-Allow-Methods", "GET, OPTIONS")
        super().end_headers()

    def do_OPTIONS(self):
        if not urlsplit(self.path).path.startswith("/api/"):
            self.send_error(405)
            return
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        route = API_ROUTES.get(urlsplit(self.path).path)
        if route is not None:
            try:
                payload = route(_load_data_directory())
            except (OSError, ValueError, ET.ParseError) as error:
                self._send_json({"error": str(error)}, status=500)
                return
            self._send_json(payload)
            return
        super().do_GET()

    def _send_json(self, payload, status=200):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main():
    web_root = PROJECT_ROOT / "build" / "web"
    if not (web_root / "index.html").is_file():
        raise SystemExit(f"Web build not found at {web_root}. Run flutter build web --release.")

    handler = partial(NoCacheHandler, directory=str(web_root))
    server = ThreadingHTTPServer(("0.0.0.0", PORT), handler)
    print(f"Serving {web_root} on http://0.0.0.0:{PORT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()