#!/usr/bin/env python3
"""Grade refine eval runs against the checks in evals.json. All checks are common ones of harness.py.

Usage: grade.py <iteration-dir>
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3] / "evals"))
import harness  # noqa: E402

EVALS = HERE / "evals.json"
load_run = harness.load_common


def run_check(check, run):
    raise ValueError(f"unknown check type {check['type']}")


if __name__ == "__main__":
    harness.grade_main(__doc__, EVALS, load_run, run_check)
