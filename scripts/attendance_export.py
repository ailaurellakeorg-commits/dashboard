from __future__ import annotations

import argparse
import os
import re
import shutil
import sys
import time
from datetime import datetime
from pathlib import Path

from playwright.sync_api import TimeoutError as PlaywrightTimeoutError
from playwright.sync_api import sync_playwright

PORTAL_URL = "https://mclaure.attendanceondemand.com/mobile/mss3.aew/default"
CREDENTIALS_FILE = Path(__file__).with_name("time_tracker_credentials.txt")
LOGIN_TIMEOUT_MS = 5 * 60 * 1000
DOWNLOAD_TIMEOUT_MS = 2 * 60 * 1000
DATA_SETTLE_MS = 5_000
ACTION_DELAY_MS = 3_000
PERIOD_RANGE_PATTERN = re.compile(
    r"From\s+\w{3}\s+[A-Za-z]{3}-\d{1,2}\s+\d{2,4}"
    r"\s+to\s+\w{3}\s+[A-Za-z]{3}-\d{1,2}\s+\d{2,4}"
)
PERIOD_RANGE_DATES_PATTERN = re.compile(
    r"From\s+\w{3}\s+(?P<start>[A-Za-z]{3}-\d{1,2}\s+\d{2,4})"
    r"\s+to\s+\w{3}\s+(?P<end>[A-Za-z]{3}-\d{1,2}\s+\d{2,4})"
)


def _unique_destination(download_dir: Path, suggested_name: str) -> Path:
    filename = Path(suggested_name).name
    if not filename or filename in {".", ".."}:
        filename = f"attendance-previous-period-{datetime.now():%Y%m%d-%H%M%S}.xml"

    destination = download_dir / filename
    if not destination.exists():
        return destination

    stem = Path(filename).stem
    suffix = Path(filename).suffix
    index = 1
    while True:
        candidate = download_dir / f"{stem} ({index}){suffix}"
        if not candidate.exists():
            return candidate
        index += 1


def _copy_to_archive(source: Path, archive_dir: Path) -> Path:
    archive_dir.mkdir(parents=True, exist_ok=True)
    destination = _unique_destination(archive_dir, source.name)
    shutil.copy2(source, destination)
    return destination


def _period_date_codes(period_range_text: str) -> tuple[str, str]:
    match = PERIOD_RANGE_DATES_PATTERN.search(period_range_text)
    if match is None:
        raise ValueError(f"Could not parse previous-period dates from: {period_range_text}")

    def parse_date(value: str) -> datetime:
        year_width = len(value.rsplit(maxsplit=1)[-1])
        date_format = "%b-%d %y" if year_width == 2 else "%b-%d %Y"
        return datetime.strptime(value, date_format)

    return tuple(
        parse_date(match.group(boundary)).strftime("%y%m%d")
        for boundary in ("start", "end")
    )


def _export_filename(
    period_name: str,
    start_code: str,
    end_code: str,
    exported_at: datetime,
) -> str:
    timestamp = exported_at.strftime("%Y%m%d%H%M%S")
    if period_name == "Previous Period":
        return (
            f"previous_period_from_{start_code}_to_{end_code}_at_"
            f"{timestamp}.xml"
        )
    if period_name == "Yesterday":
        if start_code != end_code:
            raise ValueError("Yesterday report did not contain a single-day date range.")
        return f"yesterday_{start_code}_at_{timestamp}.xml"
    raise ValueError(f"Unsupported attendance period: {period_name}")


def _wait_for_data(page) -> None:
    page.wait_for_timeout(DATA_SETTLE_MS)


def _click(page, locator) -> None:
    locator.click()
    page.wait_for_timeout(ACTION_DELAY_MS)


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


def _wait_for_login(page) -> None:
    account_field = page.get_by_role("textbox", name="Your Account Name")
    try:
        account_field.wait_for(state="visible", timeout=15_000)
    except PlaywrightTimeoutError:
        raise RuntimeError("The portal login form did not appear in the fresh browser session.")

    login, password = _read_credentials()
    account_field.fill(login)
    page.get_by_role("textbox", name="Password").fill(password)
    _click(page, page.get_by_role("button", name="enter", exact=True))
    page.get_by_text("Log Out", exact=True).wait_for(
        state="visible",
        timeout=LOGIN_TIMEOUT_MS,
    )
    _wait_for_data(page)


def _open_previous_period_summary(page) -> None:
    summary = page.get_by_text("Time Card Summary (Previous)", exact=True).first
    if not summary.is_visible():
        _click(page, page.get_by_text("Daily Operations", exact=True))
        summary.wait_for(state="visible", timeout=15_000)
    _click(page, summary)
    _wait_for_data(page)


def _select_period(page, period_name: str) -> tuple[str, str]:
    period = page.get_by_role("combobox", name="Period:")
    period.wait_for(state="visible", timeout=15_000)
    period_range = page.get_by_text(PERIOD_RANGE_PATTERN).first
    current_period = period.input_value().strip()
    if current_period != period_name:
        old_range_text = period_range.inner_text(timeout=15_000)
        _click(page, period)
        period.fill("")
        period.press_sequentially(period_name, delay=35)
        period.press("Enter")
        page.wait_for_function(
            "expected => document.querySelector('input[name=AE_PeriodSel]')?.value === expected",
            arg=period_name,
            timeout=15_000,
        )
        _wait_for_data(page)

        deadline = time.monotonic() + 15
        current_range_text = old_range_text
        while current_range_text == old_range_text and time.monotonic() < deadline:
            current_range_text = period_range.inner_text(timeout=2_000)
            if current_range_text == old_range_text:
                page.wait_for_timeout(250)
        if current_range_text == old_range_text:
            raise RuntimeError(
                f"The report date range did not update after selecting {period_name}."
            )
    else:
        _wait_for_data(page)
        current_range_text = period_range.inner_text(timeout=15_000)

    period_codes = _period_date_codes(current_range_text)
    page.get_by_text("Excel", exact=True).wait_for(
        state="visible",
        timeout=15_000,
    )
    return period_codes


def _export_period(page, period_name: str, download_dir: Path, archive_dir: Path):
    start_code, end_code = _select_period(page, period_name)

    page.once("dialog", lambda dialog: dialog.accept())
    with page.expect_download(timeout=DOWNLOAD_TIMEOUT_MS) as pending:
        _click(page, page.get_by_text("Excel", exact=True))
        confirmation = page.get_by_text(
            "File will download momentarily.",
            exact=False,
        )
        try:
            confirmation.wait_for(state="visible", timeout=2_000)
            _click(page, page.get_by_text("OK", exact=True))
        except PlaywrightTimeoutError:
            pass

    download = pending.value
    filename = _export_filename(
        period_name,
        start_code,
        end_code,
        datetime.now(),
    )
    destination = _unique_destination(download_dir, filename)
    download.save_as(destination)
    archive_destination = _copy_to_archive(destination, archive_dir)
    return destination, archive_destination


def _export_job_hours_period(
    page,
    period_name: str,
    download_dir: Path,
    archive_dir: Path,
) -> Path:
    start_code, end_code = _select_period(page, period_name)

    page.once("dialog", lambda dialog: dialog.accept())
    with page.expect_download(timeout=DOWNLOAD_TIMEOUT_MS) as pending:
        _click(page, page.get_by_text("Excel", exact=True))
        confirmation = page.get_by_text(
            "File will download momentarily.",
            exact=False,
        )
        try:
            confirmation.wait_for(state="visible", timeout=2_000)
            _click(page, page.get_by_text("OK", exact=True))
        except PlaywrightTimeoutError:
            pass

    start_date = datetime.strptime(start_code, "%y%m%d").strftime("%Y%m%d")
    timestamp = datetime.now().strftime("%Y%m%d%H%M%S")
    if period_name == "Previous Period":
        end_date = datetime.strptime(end_code, "%y%m%d").strftime("%Y%m%d")
        filename = (
            f"job_hours_previous_from_{start_date}_to_{end_date}_at_"
            f"{timestamp}.xml"
        )
    elif period_name == "Yesterday":
        if start_code != end_code:
            raise ValueError("Job Hours Yesterday did not contain a single-day date range.")
        filename = f"job_hours_yesterday_{start_date}_at_{timestamp}.xml"
    else:
        raise ValueError(f"Unsupported Job Hours period: {period_name}")

    download = pending.value
    downloaded_path = _unique_destination(download_dir, filename)
    archive_dir.mkdir(parents=True, exist_ok=True)
    archive_destination = _unique_destination(archive_dir, filename)
    download.save_as(downloaded_path)
    shutil.move(str(downloaded_path), str(archive_destination))
    return archive_destination


def export_period_reports(
    *, download_dir: Path, archive_dir: Path, keep_browser_open: bool = True,
    headless: bool = False,
) -> tuple[list[tuple[Path, Path]], Path]:
    download_dir.mkdir(parents=True, exist_ok=True)

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=headless)
        context = browser.new_context(accept_downloads=True)
        try:
            page = context.new_page()
            page.goto(PORTAL_URL, wait_until="domcontentloaded")
            _wait_for_data(page)
            _wait_for_login(page)
            _open_previous_period_summary(page)
            exports = [
                _export_period(page, "Previous Period", download_dir, archive_dir),
                _export_period(page, "Yesterday", download_dir, archive_dir),
            ]
            _click(page, page.get_by_text("Reporting", exact=True).first)
            _click(page, page.get_by_text("Job Hours", exact=True).first)
            job_hours_destinations = [
                _export_job_hours_period(
                    page,
                    period_name,
                    download_dir,
                    archive_dir,
                )
                for period_name in ("Previous Period", "Yesterday")
            ]
            if keep_browser_open:
                for destination, archive_destination in exports:
                    print(f"Downloaded export to: {destination}", flush=True)
                    print(f"Copied export to: {archive_destination}", flush=True)
                for destination in job_hours_destinations:
                    print(f"Moved Job Hours export to: {destination}", flush=True)
                print(
                    "Chromium is staying open for review. Close its window when done; "
                    "the temporary browser session will then be discarded.",
                    flush=True,
                )
                page.wait_for_event("close", timeout=0)
            return exports, job_hours_destinations
        finally:
            context.close()
            browser.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Download attendance and Job Hours exports from Attendance on Demand."
    )
    parser.add_argument(
        "--download-dir",
        type=Path,
        default=Path(
            os.environ.get(
                "ATTENDANCE_EXPORT_DIR",
                Path.home() / "Downloads" / "AttendanceExports",
            )
        ),
        help="Destination folder (or set ATTENDANCE_EXPORT_DIR).",
    )
    parser.add_argument(
        "--archive-dir",
        type=Path,
        default=Path(
            os.environ.get("ATTENDANCE_ARCHIVE_DIR", r"C:\DATA\time_tracker")
        ),
        help="Second copy destination (or set ATTENDANCE_ARCHIVE_DIR).",
    )
    parser.add_argument(
        "--close-when-done",
        action="store_true",
        help="Close Chromium immediately after all exports instead of waiting for you to close it.",
    )
    parser.add_argument(
        "--headless",
        action="store_true",
        help="Run Chromium without a window and close it after exporting.",
    )
    args = parser.parse_args()

    try:
        exports, job_hours_destinations = export_period_reports(
            download_dir=args.download_dir.expanduser().resolve(),
            archive_dir=args.archive_dir.expanduser().resolve(),
            keep_browser_open=not (args.close_when_done or args.headless),
            headless=args.headless,
        )
    except (PlaywrightTimeoutError, FileNotFoundError, RuntimeError, ValueError) as error:
        print(
            "Could not sign in or complete the attendance and Job Hours exports.",
            file=sys.stderr,
        )
        print(str(error), file=sys.stderr)
        return 1

    if args.close_when_done or args.headless:
        for destination, archive_destination in exports:
            print(f"Downloaded export to: {destination}")
            print(f"Copied export to: {archive_destination}")
        for destination in job_hours_destinations:
            print(f"Moved Job Hours export to: {destination}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())