#!/usr/bin/env python3
"""Run the diagram evals with headless `claude -p`, then grade them.

Each run gets its own fixture repo in a temp dir. The diagrams are in the final reply. After the run,
the C4 page moves from ~/.ai/dge-<eval>-<k>/diagrams/ to
<iteration-dir>/eval-<name>/with_skill/run-<k>/outputs/. The runs use the live skill at
~/.claude/skills/diagram.
"""
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402
import grade  # noqa: E402

HOME = Path.home()
ALLOWED_TOOLS = "Bash Read Grep Glob Skill Edit(~/.ai/**)"


def setup(ev, k, repos, run_dir):
    return harness.setup_with_slug(HERE / ev["fixture"], repos / f"dge-{ev['name']}-{k}",
                                   ev["prompt"], run_dir)


def collect(ev, ctx, run_dir):
    work_dir = HOME / ".ai" / ctx["slug"]
    if work_dir.is_dir():
        for path in work_dir.iterdir():
            shutil.move(path, run_dir / "outputs" / path.name)
        work_dir.rmdir()


if __name__ == "__main__":
    harness.use_own_daemon()
    harness.run_main(__doc__, HERE, "dge-", ALLOWED_TOOLS, [HOME / ".ai", HOME / ".claude" / "skills"],
                     setup, collect, grade.load_run, grade.run_check)
