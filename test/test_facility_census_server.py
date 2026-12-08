import csv
import os
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

from tool.lan_server import load_facility_census


class FacilityCensusServerTest(unittest.TestCase):
    def test_reads_facility_units_without_resident_identifiers(self):
        columns = [
            "Facility_Type", "Unit_Number", "AdmissionDate", "DischargeDate",
            "Level_of_Care", "Payor_Type", "Profile_ID",
        ]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "ExpAdmitBase.csv"
            with path.open("w", encoding="utf-8-sig", newline="") as output:
                writer = csv.DictWriter(output, fieldnames=columns)
                writer.writeheader()
                writer.writerows([
                    dict(zip(columns, ["AL", "101", "12/01/2026", "12/03/2026", "L1", "PRIV", "1"])),
                    dict(zip(columns, ["AL", "102", "12/01/2026", "", "L1", "PRIV", "1"])),
                    dict(zip(columns, ["AL", "101", "12/03/2026", "", "L2", "PRIV", "2"])),
                    dict(zip(columns, ["IL", "201", "12/01/2026", "", "IL1", "PRIV", "3"])),
                    dict(zip(columns, ["CC", "301", "12/01/2026", "", "SK", "PRIV", "4"])),
                    dict(zip(columns, ["", "", "12/01/2026", "", "", "PRIV", "5"])),
                ])
            modified_at = datetime(2026, 12, 4, 12).timestamp()
            os.utime(path, (modified_at, modified_at))
            result = load_facility_census(directory)
            self.assertEqual(result["asOfDate"], "2026-12-04")
            self.assertNotEqual(
                result["asOfDate"],
                datetime.fromtimestamp(path.stat().st_ctime).date().isoformat(),
            )
            self.assertEqual([facility["type"] for facility in result["facilities"]], ["AL", "IL"])
            al_stays = result["facilities"][0]["units"][0]["stays"]
            self.assertEqual(len(al_stays), 2)
            self.assertEqual(al_stays[0]["dischargeDate"], "2026-12-03")
            self.assertIsNone(al_stays[1]["dischargeDate"])
            census_by_day = result["facilities"][0]["dailyCensus"]
            self.assertEqual(census_by_day["2026-12-01"], 1)
            self.assertEqual(census_by_day["2026-12-03"], 2)
            self.assertEqual(census_by_day[result["asOfDate"]], 2)
            self.assertNotIn("2026-12-05", census_by_day)
            self.assertNotIn("Profile_ID", str(result))

    def test_missing_file_is_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(FileNotFoundError):
                load_facility_census(directory)


if __name__ == "__main__":
    unittest.main()