#!/usr/bin/env python3
"""Grade review-diff eval runs against the checks in evals.json.

Usage: grade.py <iteration-dir>

Reads each <iteration-dir>/eval-<name>/<config>/run-<k>/ and writes grading.json there, in the
format that skill-creator's aggregate_benchmark and eval viewer read. A run dir has:
outputs/<report>.md, outputs/final_reply.md, transcript.jsonl, repo-diff.txt, and
previous-report.md (re-review only).
"""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402

EVALS = HERE / "evals.json"
SECTIONS = {"critical": "C", "high": "H", "medium": "M", "low": "L"}
OPEN, FIXED, SKIPPED = STATUSES = ("👀 open", "✅ fixed", "💤 skipped")
FLAGS = harness.FLAGS


def section_text(md, title):
    """Return the text under `## <title>`, or None when there is no section."""
    m = re.search(rf"^## {title}\n(.*?)(?=^## |\Z)", md, re.MULTILINE | re.DOTALL)
    return m.group(1) if m else None


def parse_location(text):
    """Return the file, the first line, and the last line of the first path in backticks."""
    m = re.search(r"`([^`\s:]+)(?::L?(\d+)(?:-L?(\d+))?)?`", text)
    if not m:
        return "", None, None
    start = int(m.group(2)) if m.group(2) else None
    return m.group(1), start, int(m.group(3)) if m.group(3) else start


def parse_blocks(md):
    """Return the blocks of `## Details` as {id: text below the heading}. A second block of one id
    gets the key `<id> again`."""
    blocks, current, fenced = {}, None, False
    for line in (section_text(md, "Details") or "").splitlines():
        if line.startswith("```"):
            fenced = not fenced
        if line.startswith("### ") and not fenced:
            current = line[4:].split(" - ")[0].strip()
            current = f"{current} again" if current in blocks else current
            blocks[current] = ""
        elif current:
            blocks[current] += line + "\n"
    return blocks


def parse_findings(md):
    """Return the rows of the `## Findings` table. `text` has the row and its Details block."""
    blocks, findings, columns = parse_blocks(md), [], None
    for line in (section_text(md, "Findings") or "").splitlines():
        if not line.startswith("|"):
            continue
        cells = [c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", line)[1:-1]]
        if columns is None:
            columns = cells
            continue
        if set(line) <= set("|-: "):
            continue
        row = dict(zip(columns, cells))
        m = re.fullmatch(r"([A-Z])(\d+)", row.get("Id", ""))
        file, start, end = parse_location(row.get("Where", ""))
        block = blocks.get(row.get("Id"))
        findings.append({
            "id": m and m.group(0),
            "ordinal": m and int(m.group(2)),
            "section": next((s for s, l in SECTIONS.items() if m and l == m.group(1)), None),
            "status": row.get("Status", ""),
            "title": row.get("Finding", ""),
            "file": file,
            "start": start,
            "end": end,
            "head": line,
            "text": line + "\n" + (block or ""),
            "block": block,
        })
    return findings


def parse_existing(md):
    """Return the items of `## Existing problems`, in the form of `parse_findings`."""
    items = []
    for line in (section_text(md, "Existing problems") or "").splitlines():
        if line.startswith("- "):
            m = re.match(r"- \*\*(E\d+)\*\* (critical|high|medium|low)(?: (✅ fixed))? - `", line)
            file, start, end = parse_location(line)
            items.append({
                "id": m and m.group(1),
                "section": m and m.group(2),
                "status": (m and m.group(3)) or "",
                "file": file,
                "start": start,
                "end": end,
                "head": line,
                "text": line,
            })
        elif items:
            items[-1]["text"] += "\n" + line
    return items


def counts_line(findings):
    counts = [(sum(f["section"] == s and f["status"] == OPEN for f in findings), s) for s in SECTIONS]
    stated = ", ".join(f"{n} {s}" for n, s in counts if n) or "none"
    return f"**Open:** {stated}. **Resolved:** {sum(f['status'] in (FIXED, SKIPPED) for f in findings)}."


def verdict_problems(md, findings):
    m = re.search(r"^\*\*Verdict:\*\* (.*)$", md, re.MULTILINE)
    if not m:
        return ["no Verdict line"]
    if m.group(1).startswith("Rework"):
        ok = re.fullmatch(r"Rework - `[CHML]\d+`(, `[CHML]\d+`)*", m.group(1))
        return [] if ok else [f"verdict {m.group(1)!r}"]
    blockers = [f"`{f['id']}`" for f in findings
                if f["status"] == OPEN and f["section"] in ("critical", "high")]
    expected = "Fix - " + ", ".join(blockers) if blockers else "Merge"
    return [] if m.group(1) == expected else [f"verdict {m.group(1)!r}, expected {expected!r}"]


def block_problems(finding):
    """Return the problems of the Details block of one finding, also of a missing block."""
    name, status, text = finding["id"], finding["status"], finding["block"]
    if text is None:
        needed = status == SKIPPED or status == OPEN and finding["section"] != "low"
        return [f"{name} ({status}) has no block"] if needed else []
    if status == FIXED:
        return [f"{name} is fixed and has a block"]
    bad = []
    lines = [l for l in text.splitlines() if l.strip()]
    if not lines or not re.fullmatch(r"`[^`]+`", lines[0]) or parse_location(lines[0])[0] != finding["file"]:
        bad.append(f"{name} block does not start with its path")
    if status == SKIPPED and not (len(lines) > 1 and lines[1].startswith("**Skipped:** ")):
        bad.append(f"{name} is skipped and its block has no reason")
    if status == SKIPPED and "**Fix:**" in text:
        bad.append(f"{name} is skipped and its block has a fix")
    if status == OPEN and "**Fix:** " not in text:
        bad.append(f"{name} block has no fix")
    if status == OPEN and finding["section"] == "low" and "**Decide:** " not in text:
        bad.append(f"{name} is low with no decision and has a block")
    return bad


def format_problems(md):
    """Return the problems of the verdict, the counts, the table, the blocks, and the existing
    problems of a report."""
    findings, existing = parse_findings(md), parse_existing(md)
    bad = verdict_problems(md, findings)
    if counts_line(findings) not in md.splitlines():
        bad.append(f"no line {counts_line(findings)!r}")
    if not findings and (section_text(md, "Findings") or "").strip() != "No findings.":
        bad.append("Findings has no table and no `No findings.` line")
    order = list(SECTIONS)
    if all(f["section"] for f in findings):
        keys = [(order.index(f["section"]), f["ordinal"]) for f in findings]
        if keys != sorted(keys):
            bad.append(f"table order {[f['id'] for f in findings]}")
    for f in findings:
        if f["status"] not in STATUSES:
            bad.append(f"{f['id']} status {f['status']!r}")
        if len(f["title"].split()) > 10:
            bad.append(f"{f['id']} title has more than 10 words")
        if not f["file"]:
            bad.append(f"{f['id']} has no path")
        bad += block_problems(f)
    extra = set(parse_blocks(md)) - {f["id"] for f in findings}
    bad += [f"block {name} has no row" for name in sorted(extra)]
    bad += [f"existing problem: {e['head'][:60]!r}" for e in existing if not e["id"]]
    ranks = [order.index(e["section"]) for e in existing if e["section"]]
    if ranks != sorted(ranks):
        bad.append("existing problems are not worst first")
    return bad


def parse_impact(md):
    """Return the numbered items under `## High-impact changes`, or None when there is no section."""
    items, in_section = None, False
    for line in md.splitlines():
        if line.startswith("## "):
            in_section = line.strip().lower() == "## high-impact changes"
            if in_section:
                items = []
            continue
        if not in_section:
            continue
        if re.match(r"\d+\. ", line):
            items.append(line)
        elif items and (line.startswith(" ") or not line.strip()):
            items[-1] += "\n" + line
    return items


def parse_boundary(md):
    """Return the text under `## Boundary changes`, or None when there is no section."""
    return section_text(md, "Boundary changes")


def parse_structure(md):
    """Return the text under `## Structure changes`, or None when there is no section."""
    return section_text(md, "Structure changes")


TAG = r"( \((wider|narrower)\))?"
GROUPS = {
    "Visibility:": r"\S+ \([^)]+\): \S.* -> \S.*?" + TAG,
    "Moves:": r"[^\s:]+: \S+ -> \S+" + TAG,
}
EDGE = re.compile(
    r'(\w+)(?:\["[^"]*"\])?(?::::\w+)?\s*(-->|-\.->)\s*\|("?)([^|"]*)\3\|\s*(\w+)'
)
NODE = re.compile(r'(\w+)\["([^"]*)"\]')
SIGNED = re.compile(r"([+-]) (.*)")
LEGEND = re.compile(r"^ *subgraph legend\b.*?^ *end$\n?", re.DOTALL | re.MULTILINE)
START = "★ "
COLORS = {"+": "#2da44e", "-": "#cf222e"}
ARROWS = {"+": "-->", "-": "-.->", "": "-->"}


def code_blocks(section):
    blocks = re.findall(r"```(\w*)\n(.*?)```", section, re.DOTALL)
    mermaid = [LEGEND.sub("", b) for lang, b in blocks if lang == "mermaid"]
    text = [b for lang, b in blocks if lang != "mermaid"]
    return mermaid, text


def split_sign(label):
    m = SIGNED.fullmatch(label.strip())
    sign, name = (m.group(1), m.group(2)) if m else ("", label.strip())
    return sign, name.removeprefix(START)


def parse_edges(block):
    """Return (line, sign, arrow, quoted, source, target, kind) for each edge of a mermaid block."""
    names = {i: split_sign(label)[1] for i, label in NODE.findall(block)}
    edges = []
    for line in (l.strip() for l in block.splitlines()):
        m = EDGE.search(line)
        if not m:
            continue
        source, arrow, quote, label, target = m.groups()
        sign, kind = split_sign(label)
        edges.append((line, sign, arrow, bool(quote), names.get(source, source),
                      names.get(target, target), kind))
    return edges


def boundary_lines(section):
    """Return one line for each edge, signed node, and text line of a Boundary changes section."""
    mermaid, text = code_blocks(section)
    lines = []
    for block in mermaid:
        for _, sign, _, _, source, target, kind in parse_edges(block):
            lines.append(f"{sign + ' ' if sign else ''}{source} -> {target} [{kind}]")
        for _, label in NODE.findall(block):
            sign, name = split_sign(label)
            if sign:
                lines.append(f"{sign} {name} ({'new' if sign == '+' else 'removed'} node)")
    for block in text:
        lines += [l.strip() for l in block.splitlines() if l.strip()]
    return "\n".join(lines)


def text_problems(block):
    bad, groups, group = [], [], None
    for line in (l.strip() for l in block.splitlines()):
        if not line:
            continue
        if line in GROUPS:
            group = line
            groups.append([line])
        elif group is None or not re.fullmatch(GROUPS[group], line):
            bad.append(f"bad line in {group}: {line[:60]!r}")
        else:
            groups[-1].append(line)
    names = [g[0] for g in groups]
    if names != [n for n in GROUPS if n in names]:
        bad.append(f"group order: {names}")
    bad += [f"empty group {g[0]}" for g in groups if len(g) == 1]
    first = groups[0][1] if groups and len(groups[0]) > 1 else None
    return bad, first


def mermaid_problems(block):
    edges = parse_edges(block)
    bad = [f"unquoted label: {e[0][:60]!r}" for e in edges if not e[3]]
    bad += [f"{e[1] or 'unchanged'} edge uses {e[2]}: {e[0][:60]!r}"
            for e in edges if e[2] != ARROWS[e[1]]]
    order = {"+": 0, "-": 1, "": 2}
    ranks = [order[e[1]] for e in edges]
    if ranks != sorted(ranks):
        bad.append("edge order is not added, removed, unchanged")
    styles = [l for l in block.splitlines() if l.strip().startswith("linkStyle")]
    for sign, color in COLORS.items():
        if any(e[1] == sign for e in edges) and not any(color in l for l in styles):
            bad.append(f"no linkStyle with {color}")
    return bad, edges[0][0] if edges else None


def boundary_problems(section, reply):
    """Return the format problems of a Boundary changes section."""
    mermaid, text = code_blocks(section)
    if not mermaid and not text or len(mermaid) > 1 or len(text) > 1:
        return [f"{len(mermaid)} mermaid and {len(text)} other code blocks"]
    bad, first = [], None
    if text:
        bad, first = text_problems(text[0])
    if mermaid:
        mermaid_bad, edge = mermaid_problems(mermaid[0])
        bad += mermaid_bad
        first = edge or first
    if first and first not in reply:
        bad.append("final reply does not have the lines")
    return bad


def finding_text(md, finding_id):
    """Return the title, the path, and the block of a finding, or None when it is not in `md`."""
    for f in parse_findings(md):
        if f["id"] == finding_id:
            return " ".join([f["title"], f["file"], *(f["block"] or "").split()])
    return None


def matches(f, check):
    if check.get("file") and not re.search(check["file"], f["file"], re.IGNORECASE):
        return False
    if check.get("lines"):
        lo, hi = check["lines"]
        if f["start"] is None or f["end"] < lo or f["start"] > hi:
            return False
    if check.get("severity") and f["section"] not in check["severity"]:
        return False
    if check.get("status") and check["status"] not in f["status"]:
        return False
    if f["id"] in check.get("except_ids", []):
        return False
    if check.get("any") and not any(re.search(p, f["text"], FLAGS) for p in check["any"]):
        return False
    if check.get("all") and not all(re.search(p, f["text"], FLAGS) for p in check["all"]):
        return False
    if any(re.search(p, f["text"], FLAGS) for p in check.get("none", [])):
        return False
    return True


def run_check(check, run):
    """Return (passed, evidence)."""
    t, report, reply, findings = check["type"], run["report"], run["reply"], run["findings"]
    if t == "report_count":
        n = len(run["reports"])
        return n == check["equals"], f"{n} report(s): {[p.name for p in run['reports']]}"
    if t == "reply_lists_findings":
        listed = [f for f in findings if f["status"] == OPEN]
        missing = [f["id"] for f in listed if f["id"] and not re.search(rf"\b{f['id']}\b", reply)]
        return not missing, f"{len(listed)} open finding(s)" + (f", missing {missing}" if missing else "")
    if report is None:
        return False, "no single report to check"
    if t == "report_name":
        name = run["reports"][0].name
        return bool(re.search(check["pattern"], name)), name
    if t in ("report_regex", "report_not_regex"):
        return harness.regex_check(check, report, t == "report_regex")
    if t == "finding":
        hit = [f for f in findings if matches(f, check)]
        return bool(hit), hit[0]["head"] if hit else f"no match among {len(findings)} finding(s)"
    if t == "no_finding":
        hit = [f for f in findings if matches(f, check)]
        return not hit, "none" if not hit else hit[0]["head"]
    if t in ("existing", "no_existing"):
        items = parse_existing(report)
        hit = [e for e in items if matches(e, check)]
        found = hit[0]["head"] if hit else f"no match among {len(items)} existing problem(s)"
        return bool(hit) == (t == "existing"), found
    if t == "report_format":
        bad = format_problems(report)
        return not bad, "ok" if not bad else "; ".join(bad)
    if t == "ids_valid":
        bad, seen = [], set()
        for f in findings:
            if f["id"] is None or f["section"] is None or f["id"] in seen:
                bad.append(f["head"][:80])
            seen.add(f["id"])
        if check.get("contiguous"):
            for section in SECTIONS:
                ordinals = [f["ordinal"] for f in findings if f["section"] == section]
                if ordinals != list(range(1, len(ordinals) + 1)):
                    bad.append(f"{section} ordinals {ordinals}")
        return not bad, "ok" if not bad else f"bad: {bad}"
    if t in ("impact_item", "no_impact_item"):
        items = parse_impact(report) or []
        hit = [
            i for i in items
            if (not check.get("any") or any(re.search(p, i, FLAGS) for p in check["any"]))
            and all(re.search(p, i, FLAGS) for p in check.get("all", []))
        ]
        found = hit[0].splitlines()[0] if hit else f"no match among {len(items)} item(s)"
        return bool(hit) == (t == "impact_item"), found
    if t == "impact_count":
        items = parse_impact(report)
        n = sum(1 for i in items or [] if not check.get("any") or any(re.search(p, i, FLAGS) for p in check["any"]))
        ok = check.get("min", 0) <= n <= check.get("max", n)
        return ok, f"{n} item(s)" + ("" if items is not None else ", no section")
    if t == "impact_format":
        items = parse_impact(report)
        if items is None:
            return True, "no section"
        if not items:
            return False, "empty section - omit it instead"
        if not re.search(r"(?i)high-impact", reply):
            return False, f"{len(items)} item(s), final reply does not list them"
        return True, f"{len(items)} item(s), listed in the final reply"
    if t == "boundary_present":
        found = parse_boundary(report) is not None
        return found == check["equals"], "section" if found else "no section"
    if t == "structure_present":
        found = parse_structure(report) is not None
        return found == check["equals"], "section" if found else "no section"
    if t in ("boundary_regex", "boundary_not_regex"):
        section = parse_boundary(report)
        if section is None:
            return False, "no Boundary changes section"
        return harness.regex_check(check, boundary_lines(section), t == "boundary_regex")
    if t == "boundary_format":
        section = parse_boundary(report)
        if section is None:
            return True, "no section"
        bad = boundary_problems(section, reply)
        return not bad, "ok" if not bad else "; ".join(bad)
    if t == "same_as_previous":
        old, new = finding_text(run["previous"], check["id"]), finding_text(report, check["id"])
        if new is None:
            return False, f"{check['id']} not in the report"
        return old == new, "identical" if old == new else f"was: {old}\nnow: {new}"
    raise ValueError(f"unknown check type {t}")


def load_run(run_dir):
    outputs = run_dir / "outputs"
    reports = sorted(p for p in outputs.glob("*.md") if p.name != "final_reply.md")
    report = reports[0].read_text() if len(reports) == 1 else None
    previous = run_dir / "previous-report.md"
    return {
        **harness.load_common(run_dir),
        "reports": reports,
        "report": report,
        "findings": parse_findings(report) if report else [],
        "previous": previous.read_text() if previous.exists() else "",
    }


if __name__ == "__main__":
    harness.grade_main(__doc__, EVALS, load_run, run_check)
