import csv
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
                    dict(zip(columns, ["AL", "101", "11/01/2026", "11/02/2026", "L1", "PRIV", "1"])),
                    dict(zip(columns, ["AL", "101", "11/02/2026", "", "L2", "PRIV", "2"])),
                    dict(zip(columns, ["IL", "201", "11/01/2026", "", "IL1", "PRIV", "3"])),
                    dict(zip(columns, ["CC", "301", "11/01/2026", "", "SK", "PRIV", "4"])),
                    dict(zip(columns, ["", "", "11/01/2026", "", "", "PRIV", "5"])),
                ])
            result = load_facility_census(directory)
            self.assertEqual(result["asOfDate"], datetime.fromtimestamp(path.stat().st_ctime).date().isoformat())
            self.assertEqual([facility["type"] for facility in result["facilities"]], ["AL", "IL"])
            al_stays = result["facilities"][0]["units"][0]["stays"]
            self.assertEqual(len(al_stays), 2)
            self.assertEqual(al_stays[0]["dischargeDate"], "2026-11-02")
            self.assertIsNone(al_stays[1]["dischargeDate"])
            self.assertNotIn("Profile_ID", str(result))

    def test_missing_file_is_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(FileNotFoundError):
                load_facility_census(directory)


if __name__ == "__main__":
    unittest.main()