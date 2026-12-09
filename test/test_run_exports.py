import os
import sys
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch

from scripts import run_exports


class RunExportsLoggingTest(unittest.TestCase):
    def test_removes_only_managed_logs_older_than_calendar_month(self):
        now = datetime(2026, 3, 31, 12)
        with tempfile.TemporaryDirectory() as directory:
            log_dir = Path(directory)
            timestamps = {
                "attendance_export_20260228115959.log": datetime(2026, 2, 28, 11, 59, 59),
                "census_export_20260228120000.log": datetime(2026, 2, 28, 12),
                "export_session_20260301000000.log": datetime(2026, 3, 1),
                "unrelated.log": datetime(2026, 1, 1),
                "census_export_20260101000000.log": datetime(2026, 3, 1),
            }
            for name, modified in timestamps.items():
                path = log_dir / name
                path.write_text("test", encoding="utf-8")
                os.utime(path, (modified.timestamp(), modified.timestamp()))

            removed, errors = run_exports._remove_old_logs(log_dir, now)

            self.assertEqual(removed, ["attendance_export_20260228115959.log"])
            self.assertEqual(errors, [])
            self.assertFalse((log_dir / removed[0]).exists())
            for name in list(timestamps)[1:]:
                self.assertTrue((log_dir / name).exists())

    def test_session_records_removed_logs(self):
        with tempfile.TemporaryDirectory() as directory:
            old_log = Path(directory) / "census_export_20200101000000.log"
            old_log.write_text("old", encoding="utf-8")
            old_time = (datetime.now() - timedelta(days=65)).timestamp()
            os.utime(old_log, (old_time, old_time))

            with (
                patch.object(sys, "argv", ["run_exports.py", "--log-dir", directory]),
                patch.object(run_exports.subprocess, "run") as execute,
            ):
                execute.return_value.returncode = 0
                self.assertEqual(run_exports.main(), 0)

            self.assertFalse(old_log.exists())
            session = next(Path(directory).glob("export_session_*.log")).read_text(encoding="utf-8")
            self.assertIn("Log cleanup: removed 1 file(s)", session)
            self.assertIn(f"Deleted old log: {old_log.name}", session)
            self.assertIn("log cleanup=success", session)

    def test_retention_crosses_year_boundary(self):
        now = datetime(2027, 1, 15, 12)
        with tempfile.TemporaryDirectory() as directory:
            old_log = Path(directory) / "export_session_20261215115959_01.log"
            old_log.write_text("old", encoding="utf-8")
            modified = datetime(2026, 12, 15, 11, 59, 59).timestamp()
            os.utime(old_log, (modified, modified))
            removed, errors = run_exports._remove_old_logs(Path(directory), now)
            self.assertEqual(removed, [old_log.name])
            self.assertEqual(errors, [])
            self.assertFalse(old_log.exists())

    def test_writes_timestamped_log_for_each_export(self):
        with tempfile.TemporaryDirectory() as directory:
            def fake_run(command, **kwargs):
                kwargs["stdout"].write(f"mock output for {command[2]}\n")
                return run_exports.subprocess.CompletedProcess(command, 0)

            with (
                patch.object(
                    sys, "argv", ["run_exports.py", "--log-dir", directory]
                ),
                patch.object(run_exports.subprocess, "run", side_effect=fake_run),
            ):
                self.assertEqual(run_exports.main(), 0)

            logs = sorted(Path(directory).glob("*.log"))
            export_logs = [path for path in logs if "_export_" in path.name]
            self.assertEqual(len(export_logs), 2)
            self.assertRegex(export_logs[0].name, r"attendance_export_\d{14}\.log")
            self.assertRegex(export_logs[1].name, r"census_export_\d{14}\.log")
            for path in export_logs:
                contents = path.read_text(encoding="utf-8")
                self.assertIn("Started:", contents)
                self.assertIn("Finished:", contents)
                self.assertIn("Status: success", contents)
                self.assertIn("Exit code: 0", contents)
                self.assertIn("mock output", contents)
            session_logs = list(Path(directory).glob("export_session_*.log"))
            self.assertEqual(len(session_logs), 1)
            session = session_logs[0].read_text(encoding="utf-8")
            self.assertIn("Planned exports: attendance, census", session)
            self.assertIn("RESULT attendance: success", session)
            self.assertIn("RESULT census: success", session)
            self.assertIn("Overall result: success", session)

    def test_session_records_failure_and_continues_to_next_export(self):
        with tempfile.TemporaryDirectory() as directory:
            def fake_run(command, **kwargs):
                kwargs["stdout"].write(f"mock output for {command[2]}\n")
                exit_code = 1 if command[2].endswith("census_export.py") else 0
                return run_exports.subprocess.CompletedProcess(command, exit_code)

            with (
                patch.object(
                    sys, "argv", ["run_exports.py", "--log-dir", directory]
                ),
                patch.object(run_exports.subprocess, "run", side_effect=fake_run),
            ):
                self.assertEqual(run_exports.main(), 1)

            session_logs = list(Path(directory).glob("export_session_*.log"))
            self.assertEqual(len(session_logs), 1)
            session = session_logs[0].read_text(encoding="utf-8")
            self.assertIn("RESULT attendance: success", session)
            self.assertIn("RESULT census: failure; exit code=1", session)
            self.assertIn("Overall result: failure; exit code=1", session)
            self.assertIn("failed exports=census", session)

    def test_cleanup_failure_is_logged_and_does_not_stop_exports(self):
        with tempfile.TemporaryDirectory() as directory:
            def fake_run(command, **kwargs):
                return run_exports.subprocess.CompletedProcess(command, 0)

            with (
                patch.object(sys, "argv", ["run_exports.py", "--log-dir", directory]),
                patch.object(run_exports, "_remove_old_logs", return_value=([], ["old.log: access denied"])),
                patch.object(run_exports.subprocess, "run", side_effect=fake_run) as execute,
            ):
                self.assertEqual(run_exports.main(), 1)

            self.assertEqual(execute.call_count, 2)
            session = next(Path(directory).glob("export_session_*.log")).read_text(encoding="utf-8")
            self.assertIn("Log cleanup error: old.log: access denied", session)
            self.assertIn("RESULT attendance: success", session)
            self.assertIn("RESULT census: success", session)
            self.assertIn("Overall result: failure", session)
            self.assertIn("log cleanup=failure", session)


if __name__ == "__main__":
    unittest.main()