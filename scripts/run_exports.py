from __future__ import annotations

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
    failed = []
    for name, script, extra_args in EXPORTS:
        print(f"=== {name} export ===", flush=True)
        command = [sys.executable, "-u", str(SCRIPTS_DIR / script), *extra_args]
        try:
            exit_code = subprocess.run(command, timeout=PER_EXPORT_TIMEOUT_SECONDS).returncode
        except subprocess.TimeoutExpired:
            print(f"{name} export timed out after {PER_EXPORT_TIMEOUT_SECONDS}s.", file=sys.stderr)
            exit_code = 1
        if exit_code != 0:
            print(f"{name} export failed with exit code {exit_code}.", file=sys.stderr)
            failed.append(name)

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
