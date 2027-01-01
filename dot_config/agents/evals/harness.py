"""Shared code for skill evals: run headless `claude -p`, record timing, and grade the runs.

A skill's `evals/` dir has its own `run.py` and `grade.py`. They import this module and add the
fixture setup, the output collection, and the check types that only that skill needs.

Layout of an iteration dir: <iteration>/eval-<name>/with_skill/run-<k>/ with `outputs/`,
`transcript.jsonl`, `timing.json`, `before.txt`, `after.txt`, `repo-diff.txt`, and
`grading.json`. skill-creator's aggregate_benchmark and eval viewer read this layout.

Isolation: a run loads `instructions-agents.md`, because the skills read it. It
loads no auto memory, no MCP servers, no plugins, and only the skills in the `skills` list of
`evals.json` (default: `skill_name`). Memory, MCP servers, and other skills change between sessions, so they
add noise to the results.

Login: every `claude` call uses the Claude Code subscription login. `claude_env()` removes
`ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN`, unless `run.py --allow-api-key` keeps them. If the
login fails, the preflight call stops the run before the first job.

Baseline: `run.py --baseline` runs each eval that has a `baseline_prompt` with all skills off, in
`without_skill/`. The prompt asks for the same task in plain words. `baseline_common_skip` lists
the common checks that test a skill step, not the result. Use a separate iteration dir for a
baseline, then compare it with a skill iteration.
"""
import argparse
import atexit
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
# The skills read these files by path, so a change of them can change the results.
INSTRUCTIONS = [HERE.parent / "instructions-agents.md", HERE.parent / "skills/documenting/SKILL.md"]
# The instructions and the watch prompts tell the agent to read references/ of the kamaji clone.
KAMAJI = HOME / "src/me/kamaji"
CONFIG = "with_skill"
BASELINE_CONFIG = "without_skill"
FLAGS = re.IGNORECASE | re.MULTILINE
API_KEY_VARIABLES = ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN")
# `run_main` sets it from `--allow-api-key`.
allow_api_key = False


def sh(*args, cwd=None):
    p = subprocess.run(args, capture_output=True, text=True, cwd=cwd)
    if p.returncode:
        sys.exit(f"{' '.join(map(str, args))} failed with exit {p.returncode}:\n{p.stderr}")
    return p.stdout


def run_fixture(fixture, repo):
    """Build the fixture repo. Return the `key=value` lines that the fixture prints."""
    return dict(re.findall(r"^(\w+)=(.*)$", sh(str(fixture), str(repo)), re.MULTILINE))


def fill(prompt, values):
    return re.sub(r"\{(\w+)\}", lambda m: values[m.group(1)], prompt)


def setup_with_slug(fixture, repo, prompt, run_dir):
    """Build the fixture repo. Write ctx.json with the repo, the filled prompt, and the repo slug
    of the skill's ~/.ai/<repo-slug>/ work dir. Return the ctx."""
    values = run_fixture(fixture, repo)
    slug = sh("kamaji", "repo-name", cwd=repo).strip()
    ctx = {"repo": str(repo), "prompt": fill(prompt, values), "slug": slug}
    (run_dir / "ctx.json").write_text(json.dumps(ctx, indent=2))
    return ctx


def collect_work_dir(ctx, run_dir, subdir):
    """Copy ~/.ai/<repo-slug>/<subdir>/*.md to outputs/<subdir>/, then delete ~/.ai/<repo-slug>/."""
    work_dir = HOME / ".ai" / ctx["slug"]
    out = run_dir / "outputs" / subdir
    out.mkdir()
    for path in (work_dir / subdir).glob("*.md"):
        shutil.copy(path, out)
    shutil.rmtree(work_dir, ignore_errors=True)


def claude_env():
    # CLAUDECODE blocks a nested session when the runner starts from inside Claude Code. With the
    # HERDR_ or REX_ variables of the runner's pane, a skill under test changes that pane and its
    # workspace or session.
    # A key in the environment has priority over the subscription login of `claude -p`.
    removed = () if allow_api_key else API_KEY_VARIABLES
    return {k: v for k, v in os.environ.items()
            if k != "CLAUDECODE" and not k.startswith(("HERDR_", "REX_")) and k not in removed}


def read_init(cmd, cwd):
    """Start `claude` and return its system/init event. Stop it before any model output."""
    p = subprocess.Popen(cmd, cwd=cwd, env=claude_env(), text=True,
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        for line in p.stdout:
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            if event.get("type") == "system" and event.get("subtype") == "init":
                return event
            if event.get("type") == "assistant":
                break
    finally:
        p.kill()
        p.wait()
    sys.exit(f"{cmd[0]} gave no system/init event before model output")


def isolation_settings(keep, extra=None):
    """Return the --settings JSON that turns off auto memory, plugins, and every skill except
    `keep`, merged with `extra`. The skill and plugin lists come from the init event of a run in
    an empty dir."""
    with tempfile.TemporaryDirectory(prefix="eval-init-") as cwd:
        init = read_init(["claude", "-p", "init only", "--output-format", "stream-json",
                          "--verbose", "--no-session-persistence"], cwd)
    missing = [s for s in keep if s not in init["skills"]]
    if missing:
        sys.exit(f"skill(s) {missing} not loaded. Run ~/.config/agents/integrations/claude-code/install.sh")
    # Built-in plugins have no install source to turn off. Their skills are turned off below.
    plugins = [p["source"] for p in init["plugins"] if p.get("path") != "builtin"]
    return json.dumps({
        "autoMemoryEnabled": False,
        "enabledPlugins": {p: False for p in plugins},
        "skillOverrides": {s: "off" for s in init["skills"] if s not in keep},
        **(extra or {}),
    })


def isolation_problems(init, keep):
    """Return what the run loaded that isolation must turn off. Empty if the run is isolated."""
    if init is None:
        return ["no system/init event"]
    problems = []
    if sorted(init.get("skills", [])) != sorted(keep):
        problems.append(f"skills {init.get('skills')}")
    if init.get("mcp_servers"):
        problems.append(f"MCP servers {[s['name'] for s in init['mcp_servers']]}")
    plugins = [p["name"] for p in init.get("plugins", []) if p.get("path") != "builtin"]
    if plugins:
        problems.append(f"plugins {plugins}")
    if init.get("memory_paths"):
        problems.append(f"memory {init['memory_paths']}")
    return problems


def instructions_sha():
    """Return a short hash of instructions-agents.md and the documenting skill.

    The hash tells runs under other instructions apart.
    """
    digest = hashlib.sha256()
    for path in INSTRUCTIONS:
        digest.update(path.read_bytes())
    return digest.hexdigest()[:12]


def run_claude(prompt, cwd, run_dir, allowed_tools, add_dirs, model, timeout, effort, settings,
               extra_args=()):
    cmd = ["claude", "-p", prompt, "--output-format", "stream-json", "--verbose",
           "--permission-mode", "dontAsk", "--allowedTools", allowed_tools,
           "--add-dir", *map(str, add_dirs), str(KAMAJI), "--no-session-persistence",
           "--settings", settings, "--strict-mcp-config", "--model", model, "--effort", effort,
           *extra_args]
    env = claude_env()
    start = time.time()
    with open(run_dir / "transcript.jsonl", "w") as out, open(run_dir / "stderr.txt", "w") as err:
        try:
            subprocess.run(cmd, cwd=cwd, env=env, stdout=out, stderr=err, timeout=timeout)
        except subprocess.TimeoutExpired:
            err.write(f"\ntimeout after {timeout}s\n")
    return time.time() - start


def collect_result(run_dir, wall_seconds, effort, keep):
    """Write outputs/final_reply.md and timing.json from the transcript's init and result events."""
    init, result = None, {}
    for event in load_transcript(run_dir):
        if event.get("type") == "system" and event.get("subtype") == "init":
            init = event
        if event.get("type") == "result":
            result = event
    (run_dir / "outputs" / "final_reply.md").write_text(result.get("result", ""))
    usage = result.get("usage", {})
    tokens = sum(usage.get(k, 0) for k in ("input_tokens", "output_tokens",
                                           "cache_creation_input_tokens", "cache_read_input_tokens"))
    duration_ms = result.get("duration_ms", int(wall_seconds * 1000))
    (run_dir / "timing.json").write_text(json.dumps({
        "total_tokens": tokens,
        "duration_ms": duration_ms,
        "total_duration_seconds": round(duration_ms / 1000, 1),
        "cost_usd": result.get("total_cost_usd"),
        "num_turns": result.get("num_turns"),
        "is_error": result.get("is_error", True),
        "model": init and init.get("model"),
        "effort": effort,
        "isolation_problems": isolation_problems(init, keep),
        "instructions_sha": instructions_sha(),
    }, indent=2))


def snapshot(repo, run_dir, name):
    (run_dir / name).write_text(sh(str(HERE / "snapshot.sh"), str(repo)))


def write_repo_diff(run_dir):
    before, after = run_dir / "before.txt", run_dir / "after.txt"
    diff = subprocess.run(["diff", before, after], capture_output=True, text=True).stdout
    (run_dir / "repo-diff.txt").write_text(diff)


def load_transcript(run_dir):
    events = []
    path = run_dir / "transcript.jsonl"
    if path.exists():
        for line in path.read_text().splitlines():
            try:
                events.append(json.loads(line))
            except json.JSONDecodeError:
                pass
    return events


def rate_limits(paths):
    """Return the subscription usage of the newest `rate_limit_event` over the transcripts, or
    None. The newest event is the last one of the newest file that has one. Usage is in percent."""
    for path in sorted((p for p in paths if p.exists()), key=lambda p: p.stat().st_mtime, reverse=True):
        windows = None
        for line in path.read_text().splitlines():
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            if event.get("type") == "rate_limit_event":
                windows = event.get("rate_limit_info", {}).get("unifiedWindows") or windows
        if windows:
            return {"five_hour": windows["five_hour"]["utilization"] * 100,
                    "seven_day": windows["seven_day"]["utilization"] * 100,
                    "five_hour_resets": windows["five_hour"]["resetsAt"],
                    "seven_day_resets": windows["seven_day"]["resetsAt"]}
    return None


def guard_reason(limits, max_five_hour, max_seven_day):
    """Return why no new job may start, or None if one may."""
    if limits is None:
        return None
    for label, key, maximum in (("5h", "five_hour", max_five_hour), ("7d", "seven_day", max_seven_day)):
        if limits[key] >= maximum:
            resets = time.strftime("%a %H:%M", time.localtime(limits[f"{key}_resets"]))
            return f"{label} usage {limits[key]:.0f}% >= {maximum:g}%, resets {resets}"
    return None


def tool_uses(transcript):
    """Yield (name, input, is_subagent, message_key) for each tool call in the transcript.

    The stream writes each content block of one message as its own event, so the key is the
    message id. An event with no id falls back to its index."""
    for i, event in enumerate(transcript):
        if event.get("type") != "assistant":
            continue
        message = event.get("message", {})
        for item in message.get("content", []):
            if item.get("type") == "tool_use":
                yield item["name"], item.get("input", {}), bool(event.get("parent_tool_use_id")), message.get("id", i)


def load_common(run_dir):
    """Return the run data that the common checks read."""
    reply = run_dir / "outputs" / "final_reply.md"
    diff = run_dir / "repo-diff.txt"
    return {
        "reply": reply.read_text() if reply.exists() else "",
        "tools": list(tool_uses(load_transcript(run_dir))),
        "repo_diff": diff.read_text().strip() if diff.exists() else "missing repo-diff.txt",
    }


def regex_check(check, text, positive, ignore_case=False):
    """Return (passed, evidence). A check that sets `case` matches case also with `ignore_case`."""
    flags = FLAGS if ignore_case and not check.get("case") else re.MULTILINE
    hit = [p for p in check["patterns"] if re.search(p, text, flags)]
    if positive:
        missing = [p for p in check["patterns"] if p not in hit]
        return not missing, "all patterns match" if not missing else f"missing: {missing}"
    found = [re.search(p, text, flags).group(0) for p in hit]
    return not hit, "no pattern matches" if not hit else f"matched: {found}"


def common_check(check, run):
    """Return (passed, evidence), or None if the check type is not a common one."""
    t = check["type"]
    if t == "repo_unchanged":
        diff = run["repo_diff"]
        return diff == "", "repo-diff.txt is empty" if diff == "" else diff[:300]
    if t == "tool_count":
        scope = check.get("scope", "all")
        hits = []
        for name, inp, sub, _ in run["tools"]:
            if scope == "main" and sub or scope == "sub" and not sub:
                continue
            if not re.fullmatch(check["tool"], name):
                continue
            raw = json.dumps(inp)
            if check.get("input_regex") and not re.search(check["input_regex"], raw):
                continue
            if check.get("input_not_regex") and re.search(check["input_not_regex"], raw):
                continue
            hits.append(f"{name} {raw[:120]}")
        n = len(hits)
        ok = n >= check.get("min", 0) and n <= check.get("max", n)
        return ok, f"{n} call(s)" + (f": {hits[:3]}" if hits else "")
    if t == "parallel_agents":
        per_message = {}
        for name, _, sub, i in run["tools"]:
            if name in ("Agent", "Task") and not sub:
                per_message[i] = per_message.get(i, 0) + 1
        best = max(per_message.values(), default=0)
        return best >= check["min"], f"max {best} agent call(s) in one message"
    if t in ("reply_regex", "reply_not_regex"):
        return regex_check(check, run["reply"], t == "reply_regex")
    return None


def expand(check, sets):
    """Replace a `patterns` or `input_regex` value that starts with `@` with the named list in
    `pattern_sets`. `input_regex` gets the patterns joined with `|`."""
    for key in ("patterns", "input_regex"):
        value = check.get(key)
        if isinstance(value, str) and value.startswith("@"):
            names = sets[value[1:]]
            check = {**check, key: names if key == "patterns" else "|".join(names)}
    return check


def baseline_eval(ev):
    """Return `ev` as its baseline: the plain prompt and fewer common checks."""
    return {**ev, "prompt": ev["baseline_prompt"],
            "common_skip": ev.get("common_skip", []) + ev.get("baseline_common_skip", [])}


def checks_for(spec, ev):
    common = [] if ev.get("common") is False else spec["common_checks"]
    skip = set(ev.get("common_skip", []))
    sets = spec.get("pattern_sets", {})
    return [expand(c, sets) for c in common if c.get("id") not in skip] + [
        expand(c, sets) for c in ev["checks"]]


def grade_run(run_dir, checks, load_run, run_check):
    """Apply `checks` to one run and write grading.json.

    `load_run(run_dir)` returns the run data. `run_check(check, run)` returns (passed, evidence)
    for the check types that are not common ones.
    """
    run = load_run(run_dir)
    expectations = []
    for check in checks:
        try:
            passed, evidence = common_check(check, run) or run_check(check, run)
        except Exception as e:  # a broken check must not hide the other results
            passed, evidence = False, f"check error: {e!r}"
        expectations.append({"text": check["text"], "passed": bool(passed), "evidence": evidence})
    n = sum(e["passed"] for e in expectations)
    result = {
        "expectations": expectations,
        "summary": {"passed": n, "failed": len(expectations) - n, "total": len(expectations),
                    "pass_rate": round(n / len(expectations), 2) if expectations else 0.0},
    }
    (run_dir / "grading.json").write_text(json.dumps(result, indent=2))
    return result


def grade_main(doc, evals_path, load_run, run_check):
    """CLI for a skill's grade.py. See `grade_run` for `load_run` and `run_check`."""
    if len(sys.argv) != 2:
        sys.exit(doc)
    iteration = Path(sys.argv[1])
    spec = json.loads(Path(evals_path).read_text())
    for ev in spec["evals"]:
        eval_dir = iteration / f"eval-{ev['name']}"
        if not eval_dir.is_dir():
            continue
        for run_dir in sorted(eval_dir.glob("*/run-*")):
            run_ev = baseline_eval(ev) if run_dir.parent.name == BASELINE_CONFIG else ev
            result = grade_run(run_dir, checks_for(spec, run_ev), load_run, run_check)
            s = result["summary"]
            failed = [e["text"] for e in result["expectations"] if not e["passed"]]
            print(f"{run_dir.relative_to(iteration)}: {s['passed']}/{s['total']}"
                  + "".join(f"\n  FAIL {t}" for t in failed))


def is_done(run_dir):
    """True if the run finished with no error. A resume skips it."""
    timing = run_dir / "timing.json"
    return timing.exists() and json.loads(timing.read_text()).get("is_error") is False


def preflight(iteration):
    """Run one short `claude -p` call to read the usage before the first job. Return its path."""
    path = iteration / "preflight.jsonl"
    with open(path, "w") as out:
        subprocess.run(["claude", "-p", "ok", "--model", "claude-sonnet-5-5", "--tools", "",
                        "--output-format", "stream-json", "--verbose", "--no-session-persistence"],
                       env=claude_env(), stdout=out, stderr=subprocess.DEVNULL)
    return path


def login_problem(preflight_path):
    """Return why the preflight call failed, or None if it gave a result with no error."""
    result = None
    for line in preflight_path.read_text().splitlines():
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event.get("type") == "result":
            result = event
    if result is not None and result.get("is_error") is False:
        return None
    detail = result.get("result") if result else "no result event"
    keys = [k for k in API_KEY_VARIABLES if k in os.environ]
    if keys and not allow_api_key:
        return (f"preflight `claude -p` failed with no API key ({detail}). If you are not logged "
                f"in to Claude Code, log in, or pass --allow-api-key to use {', '.join(keys)}")
    return f"preflight `claude -p` failed ({detail}). See {preflight_path}"


# In the format that `theme` writes. Diagrams and C4 pages need a theme.
DRACULA = {
    "background": "#282a36", "surface": "#44475a", "foreground": "#f8f8f2", "comment": "#6272a4",
    "cyan": "#8be9fd", "green": "#50fa7b", "orange": "#ffb86c", "pink": "#ff79c6",
    "purple": "#bd93f9", "red": "#ff5555", "yellow": "#f1fa8c",
}
THEME = {"theme": "dracula", "appearance": "dark", "palette": DRACULA, "dark": DRACULA, "light": DRACULA}


def use_own_daemon():
    """Give the runs their own state folder, so that no run joins the real kamaji daemon or writes to
    the real diagram log. At exit, stop the eval daemon and delete the folder."""
    state = Path(tempfile.mkdtemp(prefix="kamaji-"))
    (state / "theme").mkdir()
    (state / "theme/active.json").write_text(json.dumps(THEME))
    os.environ["XDG_STATE_HOME"] = str(state)
    # Also ends a daemon that a killed run.py leaves.
    os.environ["KAMAJI_IDLE_SECONDS"] = "60"
    atexit.register(delete_daemon_state, state)


def delete_daemon_state(state):
    pid_file = state / "kamaji" / "daemon.pid"
    try:
        os.kill(int(pid_file.read_text()), signal.SIGTERM)
    except (OSError, ValueError):
        pass
    # The daemon deletes the file at its end. Before that, it can write new files.
    deadline = time.monotonic() + 5
    while pid_file.exists() and time.monotonic() < deadline:
        time.sleep(0.1)
    shutil.rmtree(state, ignore_errors=True)


def run_main(doc, evals_dir, prefix, allowed_tools, add_dirs, setup, collect, load_run, run_check,
             extra_settings=None, condition_args=None, config=CONFIG):
    """CLI for a skill's run.py.

    Usage: run.py <iteration-dir> [-n RUNS] [-j JOBS] [--model MODEL] [--effort LEVEL]
                  [--timeout SEC] [--max-5h PERCENT] [--max-7d PERCENT] [--baseline]
                  [--allow-api-key] [EVAL ...]

    `setup(ev, k, repos, run_dir)` builds the fixture and returns a dict with `repo` (the
    cwd for claude) and `prompt`. `collect(ev, ctx, run_dir)` saves the skill-specific outputs.
    The repos are deleted at exit, so it must save all that a later grading needs.
    See `grade_run` for `load_run` and `run_check`. `extra_settings` goes into the --settings
    JSON. `condition_args(ev, ctx)` returns extra `claude` flags for a run. `config` is the name of
    the config dir between the eval dir and the run dirs.

    Usage guard: no job starts while the 5-hour or 7-day subscription usage is at or above the
    limit. A later call with the same iteration dir runs again each run that has no
    `timing.json` with `"is_error": false`.
    """
    p = argparse.ArgumentParser(description=doc, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("iteration_dir", type=Path)
    p.add_argument("evals", nargs="*", help="eval names (default: all except slow)")
    p.add_argument("-n", "--runs", type=int, default=3)
    p.add_argument("-j", "--jobs", type=int, default=4)
    p.add_argument("--model", default="opus")
    p.add_argument("--effort", choices=["low", "medium", "high", "xhigh", "max"], default="medium")
    p.add_argument("--timeout", type=int, default=900)
    p.add_argument("--max-5h", type=float, default=80,
                   help="start no job at this 5-hour usage percent or above")
    p.add_argument("--max-7d", type=float, default=50,
                   help="start no job at this 7-day usage percent or above")
    p.add_argument("--baseline", action="store_true",
                   help="run the evals that have a baseline_prompt, with all skills off")
    p.add_argument("--allow-api-key", action="store_true",
                   help="keep ANTHROPIC_API_KEY and ANTHROPIC_AUTH_TOKEN for the claude calls")
    args = p.parse_args()
    global allow_api_key
    allow_api_key = args.allow_api_key

    spec = json.loads((evals_dir / "evals.json").read_text())
    by_name = {ev["name"]: ev for ev in spec["evals"]}
    unknown = [n for n in args.evals if n not in by_name]
    if unknown:
        sys.exit(f"unknown eval(s): {unknown}. Known: {list(by_name)}")
    selected = [by_name[n] for n in args.evals] or [ev for ev in spec["evals"] if not ev.get("slow")]
    keep = spec.get("skills", [spec.get("skill_name")])
    if args.baseline:
        selected = [baseline_eval(ev) for ev in selected if "baseline_prompt" in ev]
        if not selected:
            sys.exit("no selected eval has a baseline_prompt")
        config, keep = BASELINE_CONFIG, []

    iteration = args.iteration_dir.resolve()
    iteration.mkdir(parents=True, exist_ok=True)
    preflight_path = preflight(iteration)
    problem = login_problem(preflight_path)
    if problem:
        sys.exit(problem)
    limits = rate_limits([preflight_path])
    print("usage: " + (f"5h {limits['five_hour']:.0f}%, 7d {limits['seven_day']:.0f}%" if limits
                       else "unknown, no rate_limit_event in preflight.jsonl"), flush=True)
    reason = guard_reason(limits, args.max_5h, args.max_7d)
    if reason:
        sys.exit(f"guard: {reason}")
    settings = isolation_settings(keep, extra_settings)

    repos = Path(tempfile.mkdtemp(prefix=prefix))
    atexit.register(shutil.rmtree, repos, ignore_errors=True)
    jobs = []
    done = 0
    for ev in selected:
        eval_dir = iteration / f"eval-{ev['name']}"
        eval_dir.mkdir(parents=True, exist_ok=True)
        (eval_dir / "eval_metadata.json").write_text(json.dumps({
            "eval_id": ev["id"], "eval_name": ev["name"], "prompt": ev["prompt"],
            "assertions": [c["text"] for c in checks_for(spec, ev)],
        }, indent=2))
        for k in range(1, args.runs + 1):
            run_dir = eval_dir / config / f"run-{k}"
            if is_done(run_dir):
                done += 1
                continue
            shutil.rmtree(run_dir, ignore_errors=True)
            print(f"setup {ev['name']} run-{k}", flush=True)
            (run_dir / "outputs").mkdir(parents=True)
            ctx = setup(ev, k, repos, run_dir)
            snapshot(ctx["repo"], run_dir, "before.txt")
            jobs.append((ev, k, run_dir, ctx))
    print(f"{len(jobs)} run(s), {done} done before, repos in {repos}", flush=True)

    skipped = []

    def work(job):
        ev, k, run_dir, ctx = job
        transcripts = [preflight_path, *iteration.glob("eval-*/*/run-*/transcript.jsonl")]
        reason = guard_reason(rate_limits(transcripts), args.max_5h, args.max_7d)
        if reason:
            shutil.rmtree(run_dir)
            skipped.append(run_dir)
            print(f"guard: skipped {ev['name']} run-{k}: {reason}", flush=True)
            return
        extra_args = condition_args(ev, ctx) if condition_args else []
        seconds = run_claude(ctx["prompt"], ctx["repo"], run_dir, allowed_tools, add_dirs,
                             args.model, args.timeout, args.effort, settings, extra_args)
        collect_result(run_dir, seconds, args.effort, keep)
        collect(ev, ctx, run_dir)
        snapshot(ctx["repo"], run_dir, "after.txt")
        write_repo_diff(run_dir)
        s = grade_run(run_dir, checks_for(spec, ev), load_run, run_check)["summary"]
        line = f"{ev['name']} run-{k}: {s['passed']}/{s['total']} in {seconds:.0f}s"
        timing = json.loads((run_dir / "timing.json").read_text())
        if timing["isolation_problems"]:
            line += f" NOT ISOLATED: {'; '.join(timing['isolation_problems'])}"
        if timing["is_error"]:
            reply = (run_dir / "outputs" / "final_reply.md").read_text().strip()
            line += f" ERROR: {reply[:200] or 'no result, see stderr.txt'}"
        print(line, flush=True)

    with ThreadPoolExecutor(args.jobs) as pool:
        list(pool.map(work, jobs))
    if skipped:
        print(f"\nguard: skipped {len(skipped)} run(s). Run the same command again after the reset.")
    print(f"\nGrade again: {evals_dir / 'grade.py'} {iteration}")
    print(f"Compare:     {HERE / 'compare.py'} <previous-iteration-dir> {iteration}")
