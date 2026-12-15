"""Regression tests for hard failures in the command-line simulator."""
import json
import pathlib
import sys
import tempfile
import unittest

SIM = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SIM))
import bundle  # noqa: E402
import report  # noqa: E402


class BundleTests(unittest.TestCase):
    def test_input_action_type_survives_bundle_generation(self):
        with tempfile.TemporaryDirectory() as temp:
            src = pathlib.Path(temp) / "src"

            def write_node(rel, class_name, name, children=(), extra=()):
                folder = src / rel
                folder.mkdir(parents=True, exist_ok=True)
                props = [
                    {"tag": "string", "attributes": {"name": "Name"}, "text": name, "children": []}
                ]
                props.extend(
                    {"tag": tag, "attributes": {"name": key}, "text": value, "children": []}
                    for tag, key, value in extra
                )
                (folder / "instance.json").write_text(
                    json.dumps({
                        "attributes": {"class": class_name},
                        "fields": [{"tag": "Properties", "attributes": {}, "children": props}],
                        "children": list(children),
                    }),
                    encoding="utf-8",
                )

            write_node("ReplicatedStorage", "Folder", "ReplicatedStorage", ["ReplicatedStorage/Inputs"])
            write_node("ReplicatedStorage/Inputs", "Folder", "Inputs", ["ReplicatedStorage/Inputs/Move"])
            write_node(
                "ReplicatedStorage/Inputs/Move",
                "InputAction",
                "Move",
                extra=[("token", "Type", "2")],
            )
            generated, count = bundle.build(src)
            self.assertEqual(count, 0)
            self.assertIn("Type=2", generated)


class ReportTests(unittest.TestCase):
    def parse_lines(self, lines, status=0):
        with tempfile.TemporaryDirectory() as temp:
            path = pathlib.Path(temp) / "scenario.log"
            path.write_text("".join(line + "\n" for line in lines), encoding="utf-8")
            return report.parse("test", path, None, status=status)

    def test_nonzero_process_status_cannot_be_green_after_done(self):
        result = self.parse_lines(['@@DONE {"time": 1}'], status=1)
        self.assertTrue(result["done"])
        self.assertEqual(result["status"], 1)
        self.assertFalse(result["ok"])

    def test_runtime_errors_and_warnings_fail_even_when_process_exits_zero(self):
        error = self.parse_lines([
            '@@ERROR {"world":"server","message":"script failed"}',
            '@@DONE {"time": 1}',
        ])
        warning = self.parse_lines([
            '@@WARN {"world":"client","message":"unexpected warning"}',
            '@@DONE {"time": 1}',
        ])
        self.assertFalse(error["ok"])
        self.assertFalse(warning["ok"])

    def test_failed_check_and_missing_done_fail(self):
        failed_check = self.parse_lines([
            '@@CHECK {"name":"physics","passed":0,"failed":1}',
            '@@DONE {"time": 1}',
        ])
        unfinished = self.parse_lines(['@@CHECK {"name":"physics","passed":1,"failed":0}'])
        self.assertFalse(failed_check["ok"])
        self.assertFalse(unfinished["ok"])

    def test_clean_completed_report_passes(self):
        result = self.parse_lines([
            '@@CHECK {"name":"physics","passed":1,"failed":0}',
            '@@DONE {"time": 1}',
        ])
        self.assertTrue(result["ok"])


if __name__ == "__main__":
    unittest.main()
