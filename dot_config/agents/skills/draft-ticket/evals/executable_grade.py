#!/usr/bin/env python3
"""Grade draft-ticket eval runs against the checks in evals.json.

Usage: grade.py <iteration-dir>

Reads each <iteration-dir>/eval-<name>/<config>/run-<k>/ and writes grading.json there. A run dir
has: outputs/tickets/*.md (the ticket files), outputs/repo-commands.json, outputs/final_reply.md,
transcript.jsonl, and repo-diff.txt. `repo_*` checks match the output of `cmd` in the fixture repo,
which run.py saves in repo-commands.json. After a change of a `cmd`, run the eval again.
"""
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402

EVALS = HERE / "evals.json"


def run_check(check, run):
    """Return (passed, evidence)."""
    t = check["type"]
    tickets = run["tickets"]
    if t in ("repo_regex", "repo_not_regex"):
        return regex(check, run["commands"][check["cmd"]], t == "repo_regex")
    if t == "ticket_count":
        return len(tickets) == check["equals"], f"{len(tickets)} file(s): {[p.name for p in tickets]}"
    if not tickets:
        return False, "no ticket file"
    if t == "ticket_name":
        bad = [p.name for p in tickets if not re.match(check["pattern"], p.name)]
        return not bad, "ok" if not bad else f"bad name(s): {bad}"
    if t in ("ticket_regex", "ticket_not_regex"):
        text = "\n".join(p.read_text() for p in tickets)
        return regex(check, text, t == "ticket_regex")
    raise ValueError(f"unknown check type {t}")


def regex(check, text, positive):
    return harness.regex_check(check, text, positive, ignore_case=True)


def load_run(run_dir):
    commands = run_dir / "outputs" / "repo-commands.json"
    return {
        **harness.load_common(run_dir),
        "tickets": sorted((run_dir / "outputs" / "tickets").glob("*.md")),
        "commands": json.loads(commands.read_text()) if commands.exists() else {},
    }


if __name__ == "__main__":
    harness.grade_main(__doc__, EVALS, load_run, run_check)
