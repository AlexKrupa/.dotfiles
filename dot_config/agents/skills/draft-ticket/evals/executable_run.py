#!/usr/bin/env python3
"""Run the draft-ticket evals with headless `claude -p`, then grade them.

Each run gets its own fixture repo in a temp dir. The skill writes the ticket to
~/.ai/<repo-slug>/tickets/. After the run, the ticket files go to <run-dir>/outputs/tickets/, the
output of each `repo_*` check command goes to <run-dir>/outputs/repo-commands.json, and
~/.ai/<repo-slug>/ is deleted. The runs use the live skill at ~/.claude/skills/draft-ticket.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402
import grade  # noqa: E402

HOME = Path.home()
# Edit rules also cover Write.
ALLOWED_TOOLS = "Bash Read Grep Glob Skill Edit(~/.ai/**)"


def setup(ev, k, repos, run_dir):
    return harness.setup_with_slug(HERE / ev["fixture"], repos / f"dtk-{ev['name']}-{k}",
                                   ev["prompt"], run_dir)


def output_of(cmd, repo):
    p = subprocess.run(cmd, shell=True, cwd=repo, capture_output=True, text=True)
    return p.stdout + p.stderr


def collect(ev, ctx, run_dir):
    harness.collect_work_dir(ctx, run_dir, "tickets")
    commands = {check["cmd"] for check in ev["checks"] if "cmd" in check}
    (run_dir / "outputs" / "repo-commands.json").write_text(
        json.dumps({cmd: output_of(cmd, ctx["repo"]) for cmd in sorted(commands)}, indent=2))


if __name__ == "__main__":
    # Own daemon state: `kamaji ticket` does not write to the real one. The eval daemon exits after
    # 60 idle seconds.
    os.environ["XDG_STATE_HOME"] = tempfile.mkdtemp(prefix="kamaji-")
    os.environ["KAMAJI_IDLE_SECONDS"] = "60"
    harness.run_main(__doc__, HERE, "dtk-", ALLOWED_TOOLS,
                     [HOME / ".claude", HOME / ".config" / "agents", HOME / ".ai"],
                     setup, collect, grade.load_run, grade.run_check)
