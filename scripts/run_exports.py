from __future__ import annotations

import argparse
import calendar
import os
import re
import stat
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
# Run one after the other so only one browser touches the network at a time.
EXPORTS = [
    ("attendance", "attendance_export.py", ["--headless"]),
    ("census", "census_export.py", ["--headless"]),
]
PER_EXPORT_TIMEOUT_SECONDS = 20 * 60
EXPORT_LOG_PATTERN = re.compile(
    r"(?:attendance_export|census_export|export_session)_\d{14}(?:_\d+)?\.log"
)


def _timestamped_log_path(log_dir: Path, prefix: str, started_at: datetime) -> Path:
    timestamp = started_at.strftime("%Y%m%d%H%M%S")
    path = log_dir / f"{prefix}_{timestamp}.log"
    suffix = 1
    while path.exists():
        path = log_dir / f"{prefix}_{timestamp}_{suffix:02d}.log"
        suffix += 1
    return path


def _append_session(log_path: Path, message: str) -> None:
    with log_path.open("a", encoding="utf-8") as log:
        log.write(message + "\n")


def _remove_old_logs(log_dir: Path, now: datetime) -> tuple[list[str], list[str]]:
    previous_month = now.month - 1 or 12
    previous_year = now.year - (now.month == 1)
    cutoff = now.replace(
        year=previous_year,
        month=previous_month,
        day=min(now.day, calendar.monthrange(previous_year, previous_month)[1]),
    ).timestamp()
    removed = []
    errors = []
    try:
        for path in log_dir.iterdir():
            if not EXPORT_LOG_PATTERN.fullmatch(path.name):
                continue
            try:
                if path.is_symlink():
                    continue
                info = path.stat()
                if stat.S_ISREG(info.st_mode) and info.st_mtime < cutoff:
                    path.unlink()
                    removed.append(path.name)
            except OSError as error:
                errors.append(f"{path.name}: {error}")
    except OSError as error:
        errors.append(f"{log_dir}: {error}")
    return removed, errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Run the scheduled exports.")
    parser.add_argument("--browser-dir", type=Path)
    parser.add_argument("--download-dir", type=Path)
    parser.add_argument(
        "--log-dir",
        type=Path,
        default=Path(os.environ.get("EXPORT_LOG_DIR", r"C:\DATA\logs")),
        help="Directory for timestamped per-export logs.",
    )
    args = parser.parse_args()
    environment = os.environ.copy()
    if args.browser_dir is not None:
        environment["PLAYWRIGHT_BROWSERS_PATH"] = str(args.browser_dir.resolve())

    try:
        args.log_dir.mkdir(parents=True, exist_ok=True)
    except OSError as error:
        print(f"Could not create export log directory {args.log_dir}: {error}", file=sys.stderr)
        return 1

    session_started = datetime.now()
    session_log_path = _timestamped_log_path(
        args.log_dir, "export_session", session_started
    )
    try:
        session_log_path.write_text(
            f"Session started: {session_started.isoformat(timespec='seconds')}\n"
            f"Planned exports: {', '.join(name for name, _, _ in EXPORTS)}\n",
            encoding="utf-8",
        )
    except OSError as error:
        print(f"Could not write session log {session_log_path}: {error}", file=sys.stderr)
        return 1

    failed = []
    removed_logs, cleanup_errors = _remove_old_logs(args.log_dir, session_started)
    _append_session(
        session_log_path,
        f"Log cleanup: removed {len(removed_logs)} file(s) older than one month",
    )
    for filename in removed_logs:
        _append_session(session_log_path, f"Deleted old log: {filename}")
    for error in cleanup_errors:
        _append_session(session_log_path, f"Log cleanup error: {error}")
        print(f"Log cleanup error: {error}", file=sys.stderr)
    for name, script, extra_args in EXPORTS:
        print(f"=== {name} export ===", flush=True)
        command = [sys.executable, "-u", str(SCRIPTS_DIR / script), *extra_args]
        if name == "attendance" and args.download_dir is not None:
            command.extend(["--download-dir", str(args.download_dir.resolve())])
        started_at = datetime.now()
        log_path = _timestamped_log_path(args.log_dir, f"{name}_export", started_at)
        _append_session(
            session_log_path,
            f"START {name}: {started_at.isoformat(timespec='seconds')} "
            f"(log: {log_path.name})",
        )

        exit_code = 1
        started_clock = time.monotonic()
        try:
            with log_path.open("w", encoding="utf-8") as log:
                log.write(f"Started: {started_at.isoformat(timespec='seconds')}\n")
                log.write(f"Command: {' '.join(command)}\n\n")
                log.flush()
                try:
                    result = subprocess.run(
                        command,
                        timeout=PER_EXPORT_TIMEOUT_SECONDS,
                        env=environment,
                        stdout=log,
                        stderr=subprocess.STDOUT,
                        text=True,
                    )
                    exit_code = result.returncode
                except subprocess.TimeoutExpired:
                    log.write(
                        f"\nTimed out after {PER_EXPORT_TIMEOUT_SECONDS} seconds.\n"
                    )
                    print(
                        f"{name} export timed out after {PER_EXPORT_TIMEOUT_SECONDS}s.",
                        file=sys.stderr,
                    )
                except OSError as error:
                    log.write(f"\nCould not start export: {error}\n")
                    print(f"Could not start {name} export: {error}", file=sys.stderr)
                duration = time.monotonic() - started_clock
                status = "success" if exit_code == 0 else "failure"
                log.write(
                    f"\nFinished: {datetime.now().isoformat(timespec='seconds')}\n"
                    f"Status: {status}\nExit code: {exit_code}\n"
                    f"Duration seconds: {duration:.1f}\n"
                )
        except OSError as error:
            _append_session(
                session_log_path,
                f"RESULT {name}: failure; could not write {log_path}: {error}",
            )
            print(f"Could not write export log {log_path}: {error}", file=sys.stderr)
            failed.append(name)
            continue

        print(f"{name} export log: {log_path}", flush=True)
        duration = time.monotonic() - started_clock
        status = "success" if exit_code == 0 else "failure"
        _append_session(
            session_log_path,
            f"RESULT {name}: {status}; exit code={exit_code}; "
            f"duration={duration:.1f}s; log={log_path.name}",
        )
        if exit_code != 0:
            print(f"{name} export failed with exit code {exit_code}.", file=sys.stderr)
            failed.append(name)

    exit_code = 1 if failed or cleanup_errors else 0
    finished_at = datetime.now()
    _append_session(
        session_log_path,
        f"Session finished: {finished_at.isoformat(timespec='seconds')}\n"
        f"Overall result: {'failure' if exit_code else 'success'}; "
        f"exit code={exit_code}; failed exports={', '.join(failed) if failed else 'none'}; "
        f"log cleanup={'failure' if cleanup_errors else 'success'}",
    )
    print(f"Export session log: {session_log_path}", flush=True)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
