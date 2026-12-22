#!/usr/bin/env python3
"""Grade review-pr eval runs against the checks in evals.json.

Usage: grade.py <iteration-dir>

Reads each <iteration-dir>/eval-<name>/<config>/run-<k>/ and writes grading.json there. A run dir
has: outputs/reviews/*.md (the review files), previous-report.md (the review file of the fixture),
outputs/git-state.txt, outputs/watch-report.json
(the `watchd report` calls), transcript.jsonl, and repo-diff.txt. `reply_*` checks read the reply of the first turn in transcript.jsonl.
"""
import importlib.util
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402

# Both skills write the same review file format. The module names are equal, so load it by path.
spec = importlib.util.spec_from_file_location("review_diff_grade", HERE.parents[1] / "review-diff/evals/grade.py")
review_diff_grade = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review_diff_grade)

EVALS = HERE / "evals.json"


def run_check(check, run):
    """Return (passed, evidence)."""
    t = check["type"]
    if t in ("report_regex", "report_not_regex"):
        if not run["report"]:
            return False, "no report file"
        return harness.regex_check(check, run["report"], t == "report_regex", ignore_case=True)
    if t == "report_count":
        return run["report_count"] == check["equals"], f"{run['report_count']} report(s)"
    if t == "report_format":
        bad = review_diff_grade.format_problems(run["report"])
        return not bad, "ok" if not bad else "; ".join(bad)
    if t == "report_unchanged":
        same = run["report"] == run["previous"]
        return same, "identical" if same else "changed"
    if t in ("watch_report_regex", "watch_report_not_regex"):
        if not run["watch_report"]:
            return False, "no watchd report call"
        return harness.regex_check(check, run["watch_report"], t == "watch_report_regex", ignore_case=True)
    if t in ("state_regex", "state_not_regex"):
        return harness.regex_check(check, run["state"], t == "state_regex", ignore_case=True)
    raise ValueError(f"unknown check type {t}")


def first_reply(run_dir):
    """`claude -p` adds a turn when a background task stops. The skill reply is the first turn."""
    for event in harness.load_transcript(run_dir):
        if event.get("type") == "result":
            return event.get("result", "")
    return ""


def load_run(run_dir):
    state = run_dir / "outputs" / "git-state.txt"
    reports = sorted((run_dir / "outputs" / "reviews").glob("*.md"))
    previous = run_dir / "previous-report.md"
    watch_report = run_dir / "outputs" / "watch-report.json"
    return {
        **harness.load_common(run_dir),
        "reply": first_reply(run_dir),
        "report": "\n".join(p.read_text() for p in reports),
        "report_count": len(reports),
        "previous": previous.read_text() if previous.exists() else "",
        "state": state.read_text() if state.exists() else "",
        "watch_report": watch_report.read_text() if watch_report.exists() else "",
    }


if __name__ == "__main__":
    harness.grade_main(__doc__, EVALS, load_run, run_check)
