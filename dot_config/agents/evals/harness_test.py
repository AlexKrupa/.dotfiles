import json
import os
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

import harness


def event(five_hour, seven_day):
    return json.dumps({"type": "rate_limit_event", "rate_limit_info": {"unifiedWindows": {
        "five_hour": {"utilization": five_hour, "resetsAt": 1791674400},
        "seven_day": {"utilization": seven_day, "resetsAt": 1791900000}}}})


def limits(five_hour, seven_day):
    return {"five_hour": five_hour, "seven_day": seven_day,
            "five_hour_resets": 1791674400, "seven_day_resets": 1791900000}


class RateLimitsTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.mtime = 1_700_000_000

    def tearDown(self):
        self.dir.cleanup()

    def transcript(self, name, *lines):
        path = Path(self.dir.name) / name
        path.write_text("".join(line + "\n" for line in lines))
        self.mtime += 10
        os.utime(path, (self.mtime, self.mtime))
        return path

    def test_rate_limits_reads_newest_event(self):
        old = self.transcript("old.jsonl", event(0.9, 0.9))
        new = self.transcript("new.jsonl", event(0.5, 0.5), event(0.71, 0.6))

        result = harness.rate_limits([new, old])

        self.assertEqual(result["five_hour"], 71.0)
        self.assertEqual(result["seven_day"], 60.0)
        self.assertEqual(result["five_hour_resets"], 1791674400)

    def test_rate_limits_skips_files_with_no_event(self):
        old = self.transcript("old.jsonl", event(0.3, 0.2))
        empty_new = self.transcript("new.jsonl", '{"type":"system","subtype":"init"}')

        self.assertEqual(harness.rate_limits([old, empty_new])["five_hour"], 30.0)

    def test_rate_limits_returns_none_with_no_events(self):
        empty = self.transcript("empty.jsonl", "not json")
        missing = Path(self.dir.name) / "missing.jsonl"

        self.assertIsNone(harness.rate_limits([empty, missing]))


class GuardReasonTest(unittest.TestCase):
    def test_guard_stops_at_five_hour_limit(self):
        self.assertIn("5h", harness.guard_reason(limits(80.0, 10.0), 80, 50))

    def test_guard_stops_at_seven_day_limit(self):
        self.assertIn("7d", harness.guard_reason(limits(10.0, 50.0), 80, 50))

    def test_guard_allows_below_limits(self):
        self.assertIsNone(harness.guard_reason(limits(79.9, 49.9), 80, 50))

    def test_guard_allows_with_no_limits(self):
        self.assertIsNone(harness.guard_reason(None, 80, 50))


class LoginTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.saved = {k: os.environ.get(k) for k in harness.API_KEY_VARIABLES}
        os.environ.update({k: "secret" for k in harness.API_KEY_VARIABLES})

    def tearDown(self):
        self.dir.cleanup()
        harness.allow_api_key = False
        for key, value in self.saved.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value

    def preflight(self, *events):
        path = Path(self.dir.name) / "preflight.jsonl"
        path.write_text("".join(json.dumps(e) + "\n" for e in events))
        return path

    def test_claude_env_removes_api_keys(self):
        env = harness.claude_env()
        self.assertFalse(set(harness.API_KEY_VARIABLES) & set(env))

    def test_claude_env_removes_variables_of_the_pane(self):
        with unittest.mock.patch.dict(os.environ, {"HERDR_PANE_ID": "w1:p1", "REX_BLOCK": "b1"}):
            env = harness.claude_env()

        self.assertNotIn("HERDR_PANE_ID", env)
        self.assertNotIn("REX_BLOCK", env)

    def test_claude_env_keeps_api_keys_when_allowed(self):
        harness.allow_api_key = True
        env = harness.claude_env()
        self.assertTrue(set(harness.API_KEY_VARIABLES) <= set(env))

    def test_login_problem_is_none_after_good_result(self):
        path = self.preflight({"type": "result", "is_error": False, "result": "ok"})
        self.assertIsNone(harness.login_problem(path))

    def test_login_problem_names_flag_when_key_is_set(self):
        path = self.preflight({"type": "result", "is_error": True, "result": "Not logged in"})
        problem = harness.login_problem(path)
        self.assertIn("Not logged in", problem)
        self.assertIn("--allow-api-key", problem)

    def test_login_problem_reports_missing_result(self):
        harness.allow_api_key = True
        problem = harness.login_problem(self.preflight())
        self.assertIn("no result event", problem)
        self.assertNotIn("--allow-api-key", problem)


class OwnDaemonTest(unittest.TestCase):
    def test_exit_stops_the_daemon_and_deletes_its_state(self):
        script = """
import os
import subprocess
from pathlib import Path
import harness

harness.use_own_daemon()
state = Path(os.environ["XDG_STATE_HOME"])
subprocess.run(["kamaji", "works"], capture_output=True, cwd=harness.KAMAJI)
print(state)
print((state / "kamaji" / "daemon.pid").read_text())
"""
        run = subprocess.run([sys.executable, "-c", script], capture_output=True, text=True,
                             cwd=Path(__file__).parent)

        self.assertEqual(run.returncode, 0, run.stderr)
        state, pid = run.stdout.split()
        self.assertFalse(Path(state).exists())
        with self.assertRaises(ProcessLookupError):
            os.kill(int(pid), 0)


class RunMainTest(unittest.TestCase):
    def test_run_main_deletes_repos_when_setup_exits(self):
        script = """
import sys
from pathlib import Path
import harness

harness.preflight = lambda iteration: iteration / "preflight.jsonl"
harness.login_problem = lambda path: None
harness.isolation_settings = lambda keep, extra: "{}"

def setup(ev, k, repos, run_dir):
    (repos / "repo").mkdir()
    print("repos:", repos)
    sys.exit(3)

root = Path(sys.argv.pop(1))
harness.run_main("", root, "harness-test-", "", [], setup, None, None, None)
"""
        with tempfile.TemporaryDirectory() as root:
            spec = {"skill_name": "x", "common_checks": [],
                    "evals": [{"id": 1, "name": "a", "prompt": "p", "checks": []}]}
            (Path(root) / "evals.json").write_text(json.dumps(spec))
            run = subprocess.run([sys.executable, "-c", script, root, f"{root}/iteration"],
                                 capture_output=True, text=True, cwd=Path(__file__).parent)

        self.assertEqual(run.returncode, 3, run.stderr)
        repos = Path(run.stdout.split("repos: ")[1].strip())
        self.assertFalse(repos.exists())


if __name__ == "__main__":
    unittest.main()
