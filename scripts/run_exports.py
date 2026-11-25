from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
# Run one after the other so only one browser touches the network at a time.
EXPORTS = [
    ("attendance", "attendance_export.py", ["--headless"]),
    ("census", "census_export.py", ["--headless"]),
]
PER_EXPORT_TIMEOUT_SECONDS = 20 * 60


def main() -> int:
    parser = argparse.ArgumentParser(description="Run the scheduled exports.")
    parser.add_argument("--browser-dir", type=Path)
    parser.add_argument("--download-dir", type=Path)
    args = parser.parse_args()
    environment = os.environ.copy()
    if args.browser_dir is not None:
        environment["PLAYWRIGHT_BROWSERS_PATH"] = str(args.browser_dir.resolve())

    failed = []
    for name, script, extra_args in EXPORTS:
        print(f"=== {name} export ===", flush=True)
        command = [sys.executable, "-u", str(SCRIPTS_DIR / script), *extra_args]
        if name == "attendance" and args.download_dir is not None:
            command.extend(["--download-dir", str(args.download_dir.resolve())])
        try:
            exit_code = subprocess.run(
                command, timeout=PER_EXPORT_TIMEOUT_SECONDS, env=environment
            ).returncode
        except subprocess.TimeoutExpired:
            print(f"{name} export timed out after {PER_EXPORT_TIMEOUT_SECONDS}s.", file=sys.stderr)
            exit_code = 1
        if exit_code != 0:
            print(f"{name} export failed with exit code {exit_code}.", file=sys.stderr)
            failed.append(name)

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
