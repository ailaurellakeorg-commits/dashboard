from __future__ import annotations

import argparse
import calendar
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path

from playwright.sync_api import TimeoutError as PlaywrightTimeoutError
from playwright.sync_api import sync_playwright

LOGIN_URL = "https://login.pointclickcare.com/home/userLogin.xhtml"
CREDENTIALS_FILE = Path(__file__).with_name("census_credentials.txt")
ACTION_DELAY_MS = 3_000
STEP_TIMEOUT_MS = 30_000
LOGIN_TIMEOUT_MS = 2 * 60 * 1000
REPORT_TIMEOUT_MS = 2 * 60 * 1000
# Every box under "Show These Sections" except "All".
SECTION_IDS = [
    "ESOLsummByClient",
    "ESOLtotalByPayer",
    "ESOLsummByPayer",
    "summByPayerByHipps",
    "ESOLsummByCaseMix",
    "summByHipps",
    "ESOLsummByStatus",
    "ESOLsummByUnit",
    "ESOLsummByRType",
    "ESOLtotalByPayerReportingGroup",
    "ESOLsummByPayerReportingGroup",
    "summByPayerReportingGroupByHipps",
    "ESOLoccupancyByBed",
    "ESOLoccupancyByRoom",
]
TARGET_SECTION_ID = "ESOLtotalByPayer"  # Summary By Payer (by Day)
TABLES_SCRIPT = r"""
() => {
  const clean = s => (s || '').replace(/\s+/g, ' ').trim();
  return [...document.querySelectorAll('table')]
    .filter(t => !t.querySelector('table'))
    .map(t => [...t.querySelectorAll('tr')]
      .map(tr => [...tr.children].filter(c => /^T[DH]$/.test(c.tagName)).map(c => clean(c.innerText)))
      .filter(row => row.some(cell => cell !== '')))
    .filter(rows => rows.length);
}
"""
PAYER_ROW_PATTERN = re.compile(r"^(.*?)\s*\(([^)]+)\)$")
FILTER_PATTERN = re.compile(r"([A-Za-z ]+?):\s*(\S+(?: \S+)*?)(?=\s+[A-Z][A-Za-z ]*:|$)")


def _pause(page) -> None:
    page.wait_for_timeout(ACTION_DELAY_MS)


def _click(page, locator) -> None:
    locator.click()
    _pause(page)


def _read_credentials(path: Path = CREDENTIALS_FILE) -> tuple[str, str]:
    if not path.is_file():
        raise FileNotFoundError(
            f"Credentials file not found: {path}. Add login= and password= entries."
        )

    values = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        values[key.strip().lower()] = value.strip()

    login = values.get("login", "")
    password = values.get("password", "")
    if not login or not password:
        raise ValueError(
            f"Credentials file {path} must contain non-empty login= and password= entries."
        )
    return login, password


def _log_in(page) -> None:
    login, password = _read_credentials()
    page.goto(LOGIN_URL, wait_until="domcontentloaded")
    _pause(page)

    page.get_by_role("textbox", name="Username").fill(login)
    _click(
        page,
        page.get_by_role("button", name=re.compile(r"next|continue|sign in|log ?in", re.I)).first,
    )

    # The password is requested on a second screen.
    password_field = page.locator("input[type=password]:visible").first
    password_field.wait_for(state="visible", timeout=STEP_TIMEOUT_MS)
    username_field = page.locator("input[type=text]:visible").first
    if not username_field.input_value().strip():
        username_field.fill(login)
    password_field.fill(password)
    _click(page, page.get_by_role("button", name=re.compile(r"sign in", re.I)).first)
    page.wait_for_url(re.compile(r"/home/home\.jsp"), timeout=LOGIN_TIMEOUT_MS)
    _pause(page)


def _open_report_setup(page) -> None:
    page.get_by_text(re.compile(r"^\s*admin\s*$", re.I)).locator("visible=true").first.hover()
    _pause(page)
    _click(
        page,
        page.get_by_text(re.compile(r"^\s*reports\s*$", re.I)).locator("visible=true").first,
    )

    report_link = page.get_by_text(re.compile(r"^\s*detailed census\s*$", re.I)).locator(
        "visible=true"
    ).first
    report_link.wait_for(state="visible", timeout=STEP_TIMEOUT_MS)
    _click(page, report_link)
    page.wait_for_url(re.compile(r"rp_detailedcensusWMY\.jsp"), timeout=STEP_TIMEOUT_MS)
    _pause(page)


def _select_current_period(page, current_date: datetime) -> None:
    month = page.locator('select[name="ESOLmonth"]')
    year = page.locator('select[name="ESOLyear"]')
    year.select_option(value=str(current_date.year), timeout=STEP_TIMEOUT_MS)
    _pause(page)
    month.select_option(value=str(current_date.month), timeout=STEP_TIMEOUT_MS)
    _pause(page)
    if (
        year.input_value() != str(current_date.year)
        or month.input_value() != str(current_date.month)
    ):
        raise RuntimeError("Could not select the current census reporting period.")
    print(
        f"Selected census period: {calendar.month_name[current_date.month]} {current_date.year}",
        flush=True,
    )


def _validate_report_period(period: str, current_date: datetime) -> None:
    expected = (
        f"Monthly Census - Ending {calendar.month_name[current_date.month]} "
        f"{current_date.year}"
    )
    if " ".join(period.split()).casefold() != expected.casefold():
        raise ValueError(f"Census report period was {period!r}; expected {expected!r}.")


def _select_only_target_section(page) -> None:
    all_box = page.locator("#summarySectionsAll")
    all_box.wait_for(state="visible", timeout=STEP_TIMEOUT_MS)
    # Toggling "All" flips every section box with it; leave it unchecked.
    _click(page, all_box)
    if all_box.is_checked():
        _click(page, all_box)

    for section_id in SECTION_IDS:
        box = page.locator(f"#{section_id}")
        if box.is_checked() != (section_id == TARGET_SECTION_ID):
            _click(page, box)

    wrong = [
        section_id
        for section_id in SECTION_IDS
        if page.locator(f"#{section_id}").is_checked() != (section_id == TARGET_SECTION_ID)
    ]
    if all_box.is_checked() or wrong:
        raise RuntimeError(f"Could not select only the target section; mismatched: {wrong}")


def _run_report(page, context):
    run_report = (
        page.get_by_role("button", name=re.compile(r"run report", re.I))
        .or_(page.locator("input[value*='run report' i], a:has-text('Run Report')"))
        .locator("visible=true")
        .first
    )
    with context.expect_page(timeout=REPORT_TIMEOUT_MS) as opened:
        _click(page, run_report)
    report = opened.value
    report.wait_for_load_state("domcontentloaded", timeout=REPORT_TIMEOUT_MS)
    report.get_by_text("TOTAL DAYS").first.wait_for(state="visible", timeout=REPORT_TIMEOUT_MS)
    _pause(report)
    return report


def _after_colon(cell: str) -> str:
    return cell.split(":", 1)[1].strip() if ":" in cell else cell.strip()


def _build_document(tables: list[list[list[str]]], extracted_at: datetime) -> dict:
    if len(tables) < 3:
        raise ValueError("Unexpected report layout: expected header, filter, and grid tables.")
    header, filter_line, grid = tables[0], tables[1][0][0], tables[2]

    facility_match = re.match(r"^(.*?)\s*# (\S+)$", header[0][2])
    if facility_match is None:
        raise ValueError(f"Could not read the facility from: {header[0][2]}")

    day_cells = [cell for cell in grid[0][5:] if cell.strip().isdigit()]
    day_count = len(day_cells)

    def daily(row: list[str]) -> list[int]:
        values = row[5 : 5 + day_count]
        if len(values) != day_count or not all(value.strip().isdigit() for value in values):
            raise ValueError(f"Row '{row[0]}' does not have {day_count} daily values.")
        return [int(value) for value in values]

    payers, totals = [], {}
    for row in grid[1:]:
        payer_match = PAYER_ROW_PATTERN.match(row[0])
        if payer_match and row[1]:
            payers.append(
                {
                    "name": payer_match.group(1),
                    "code": payer_match.group(2),
                    "type": row[1],
                    "total_days": int(row[2]),
                    "daily": daily(row),
                }
            )
        else:
            key = row[0].lower().replace(" ", "_")
            totals[key] = {"total_days": int(row[2]), "daily": daily(row)}

    return {
        "report": header[1][1],
        "period": header[2][1],
        "facility": facility_match.group(1),
        "facility_id": facility_match.group(2),
        "run_date": _after_colon(header[0][0]),
        "run_time": _after_colon(header[1][0]),
        "run_by": _after_colon(header[2][0]),
        "filters": {
            key.strip().lower().replace(" ", "_"): value.strip()
            for key, value in FILTER_PATTERN.findall(filter_line)
        },
        "extracted_at": extracted_at.isoformat(timespec="seconds"),
        "days": [int(cell) for cell in day_cells],
        "payers": payers,
        "totals": totals,
    }


def _format_json(document: dict) -> str:
    def dump(value) -> str:
        return json.dumps(value, ensure_ascii=False)

    lines = ["{"]
    for key in (
        "report",
        "period",
        "facility",
        "facility_id",
        "run_date",
        "run_time",
        "run_by",
        "filters",
        "extracted_at",
        "days",
    ):
        lines.append(f'  "{key}": {dump(document[key])},')

    lines.append('  "payers": [')
    payers = document["payers"]
    for index, payer in enumerate(payers):
        comma = "," if index < len(payers) - 1 else ""
        lines.append(f"    {dump(payer)}{comma}")
    lines += ["  ],", '  "totals": {']
    totals = list(document["totals"].items())
    for index, (key, value) in enumerate(totals):
        comma = "," if index < len(totals) - 1 else ""
        lines.append(f'    "{key}": {dump(value)}{comma}')
    lines += ["  }", "}"]
    return "\n".join(lines) + "\n"


def _save(document: dict, output_dir: Path, extracted_at: datetime) -> Path:
    output_dir.mkdir(parents=True, exist_ok=True)
    stem = extracted_at.strftime("%Y%m%d%H%M%S")
    target = output_dir / f"{stem}.json"
    index = 1
    while target.exists():
        target = output_dir / f"{stem} ({index}).json"
        index += 1
    target.write_text(_format_json(document), encoding="utf-8")
    return target


def export_census(*, output_dir: Path, keep_browser_open: bool, headless: bool = False) -> Path:
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=headless)
        context = browser.new_context()
        try:
            page = context.new_page()
            _log_in(page)
            _open_report_setup(page)
            current_date = datetime.now()
            _select_current_period(page, current_date)
            _select_only_target_section(page)
            report = _run_report(page, context)

            extracted_at = datetime.now()
            document = _build_document(report.evaluate(TABLES_SCRIPT), extracted_at)
            _validate_report_period(document["period"], extracted_at)
            target = _save(document, output_dir, extracted_at)
            if keep_browser_open:
                print(f"Saved census JSON to: {target}", flush=True)
                print(
                    "Chromium is staying open for review. Close its window when done.",
                    flush=True,
                )
                report.wait_for_event("close", timeout=0)
            return target
        finally:
            context.close()
            browser.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Export the PointClickCare Detailed Census (Summary By Payer, by Day) to JSON."
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path(os.environ.get("CENSUS_OUTPUT_DIR", r"C:\DATA\census")),
        help="Folder for the JSON file (or set CENSUS_OUTPUT_DIR).",
    )
    parser.add_argument(
        "--keep-open",
        action="store_true",
        help="Leave Chromium open after saving until you close it.",
    )
    parser.add_argument(
        "--headless",
        action="store_true",
        help="Run Chromium without a window.",
    )
    args = parser.parse_args()
    if args.headless and args.keep_open:
        parser.error("--headless cannot be combined with --keep-open")

    try:
        target = export_census(
            output_dir=args.output_dir.expanduser().resolve(),
            keep_browser_open=args.keep_open,
            headless=args.headless,
        )
    except (PlaywrightTimeoutError, FileNotFoundError, RuntimeError, ValueError, OSError) as error:
        print("Could not complete the census export.", file=sys.stderr)
        print(str(error), file=sys.stderr)
        return 1

    if not args.keep_open:
        print(f"Saved census JSON to: {target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
