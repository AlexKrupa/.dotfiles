#!/usr/bin/env python3
"""Run the refine evals with headless `claude -p`, then grade them.

Each run gets its own fixture repo in a temp dir, with linked worktrees and open works. The specs of
the works are in ~/.ai/<repo-slug>/, which is deleted after the run. The runs use the live skill at
~/.claude/skills/refine.
"""
import json
import os
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3] / "evals"))
import harness  # noqa: E402
import grade  # noqa: E402

HOME = Path.home()
ALLOWED_TOOLS = ("Read Grep Glob Skill Edit(~/.ai/**) Bash(kamaji *) Bash(git *) Bash(ls *) Bash(cat *) "
                 "Bash(grep *) Bash(rg *) Bash(head *) Bash(sed *) Bash(~/.config/agents/bin/ai-workspace.sh)")


def setup(ev, k, repos, run_dir):
    values = harness.run_fixture(HERE / ev["fixture"], repos / f"rfn-{ev['name']}-{k}")
    ctx = {"repo": values["cwd"], "prompt": ev["prompt"], "slug": values["slug"]}
    (run_dir / "ctx.json").write_text(json.dumps(ctx, indent=2))
    return ctx


def collect(ev, ctx, run_dir):
    harness.collect_work_dir(ctx, run_dir, "specs")


if __name__ == "__main__":
    # Own daemon state. The eval daemon exits after 60 idle seconds.
    os.environ["XDG_STATE_HOME"] = tempfile.mkdtemp(prefix="kamaji-")
    os.environ["KAMAJI_IDLE_SECONDS"] = "60"
    harness.run_main(__doc__, HERE, "rfn-", ALLOWED_TOOLS,
                     [HOME / ".claude", HOME / ".config" / "agents", HOME / ".ai"],
                     setup, collect, grade.load_run, grade.run_check)
