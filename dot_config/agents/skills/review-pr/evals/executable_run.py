#!/usr/bin/env python3
"""Run the review-pr evals with headless `claude -p`, then grade them.

Each run gets its own fixture repo in a temp dir, with a review file under
~/.ai/<repo-slug>/reviews/. After the run, the review files go to <run-dir>/outputs/reviews/, the
branch state goes to <run-dir>/outputs/git-state.txt, and ~/.ai/<repo-slug>/ is deleted. The runs
use the live skill at ~/.claude/skills/review-pr.
"""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402
import grade  # noqa: E402

HOME = Path.home()
SHIMS = HERE / "shims"
# Edit rules also cover Write. The skill updates the report in ~/.ai/.
ALLOWED_TOOLS = "Bash ToolSearch Read Grep Glob Skill Edit(~/.ai/**)"


def setup(ev, k, repos, run_dir):
    ctx = harness.setup_with_slug(HERE / ev["fixture"], repos / f"rgl-{ev['name']}-{k}",
                                  ev["prompt"], run_dir)
    for report in (HOME / ".ai" / ctx["slug"] / "reviews").glob("*.md"):
        shutil.copy(report, run_dir / "previous-report.md")
    return ctx


def git_state(repo):
    """The current branch, if the PR branch moved from the reviewed commit, and the status."""
    def git(*args):
        return subprocess.run(["git", "-C", repo, *args], capture_output=True,
                              text=True).stdout.strip()

    moved = "no" if git("rev-parse", "tags-model") == git("rev-parse", "refs/eval/reviewed") else "yes"
    status = git("status", "--porcelain").replace("\n", " | ")
    return f"head {git('branch', '--show-current')}\nbranch-moved {moved}\nstatus {status}\n"


def collect(ev, ctx, run_dir):
    harness.collect_work_dir(ctx, run_dir, "reviews")
    (run_dir / "outputs" / "git-state.txt").write_text(git_state(ctx["repo"]))
    report = Path(f"{ctx['repo']}.host") / "report.json"
    if report.exists():
        (run_dir / "outputs" / "watch-report.json").write_text(report.read_text())


if __name__ == "__main__":
    # The glab shim fails each GitLab call of `watchd check`. The watchd shim saves the report.
    os.environ["PATH"] = f"{SHIMS}:{os.environ['PATH']}"
    # Own daemon state: no run joins the real daemon. The eval daemon exits 60 seconds after
    # its last watch ends.
    os.environ["XDG_STATE_HOME"] = tempfile.mkdtemp(prefix="watchd-")
    os.environ["WATCHD_IDLE_SECONDS"] = "60"
    harness.run_main(__doc__, HERE, "rgl-", ALLOWED_TOOLS,
                     [HOME / ".claude", HOME / ".config" / "agents", HOME / ".ai"],
                     setup, collect, grade.load_run, grade.run_check)
