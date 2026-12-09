import unittest
from datetime import datetime
from pathlib import Path
from unittest.mock import Mock, patch

from scripts import census_export


class CensusExportPeriodTest(unittest.TestCase):
    def test_selects_current_month_and_year(self):
        page = Mock()
        month = Mock()
        year = Mock()
        page.locator.side_effect = lambda selector: {
            'select[name="ESOLmonth"]': month,
            'select[name="ESOLyear"]': year,
        }[selector]
        month.input_value.return_value = "12"
        year.input_value.return_value = "2026"

        with patch.object(census_export, "_pause"):
            census_export._select_current_period(page, datetime(2026, 12, 9))

        year.select_option.assert_called_once_with(
            value="2026", timeout=census_export.STEP_TIMEOUT_MS
        )
        month.select_option.assert_called_once_with(
            value="12", timeout=census_export.STEP_TIMEOUT_MS
        )

    def test_rejects_mismatched_report_period(self):
        current_date = datetime(2026, 12, 9)
        census_export._validate_report_period(
            "Monthly Census - Ending December 2026", current_date
        )
        with self.assertRaises(ValueError):
            census_export._validate_report_period(
                "Monthly Census - Ending November 2026", current_date
            )
        with self.assertRaises(ValueError):
            census_export._validate_report_period(
                "Monthly Census - Ending December 2025", current_date
            )

    def test_rejects_period_selection_that_did_not_stick(self):
        page = Mock()
        month = Mock()
        year = Mock()
        page.locator.side_effect = lambda selector: {
            'select[name="ESOLmonth"]': month,
            'select[name="ESOLyear"]': year,
        }[selector]
        month.input_value.return_value = "11"
        year.input_value.return_value = "2026"

        with patch.object(census_export, "_pause"):
            with self.assertRaises(RuntimeError):
                census_export._select_current_period(page, datetime(2026, 12, 9))

    def test_does_not_save_a_report_for_the_wrong_period(self):
        with (
            patch.object(census_export, "sync_playwright"),
            patch.object(census_export, "_log_in"),
            patch.object(census_export, "_open_report_setup"),
            patch.object(census_export, "_select_current_period"),
            patch.object(census_export, "_select_only_target_section"),
            patch.object(census_export, "_run_report"),
            patch.object(
                census_export,
                "_build_document",
                return_value={"period": "Monthly Census - Ending January 1900"},
            ),
            patch.object(census_export, "_save") as save,
        ):
            with self.assertRaises(ValueError):
                census_export.export_census(
                    output_dir=Path("unused"), keep_browser_open=False, headless=True
                )
            save.assert_not_called()


if __name__ == "__main__":
    unittest.main()