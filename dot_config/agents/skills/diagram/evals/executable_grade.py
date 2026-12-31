#!/usr/bin/env python3
"""Grade diagram eval runs against the checks in evals.json.

Usage: grade.py <iteration-dir>

Reads each <iteration-dir>/eval-<name>/<config>/run-<k>/ and writes grading.json there. The checks
read the Mermaid blocks of outputs/final_reply.md. Check types, besides the common ones of
harness.py:

- `diagram_types`: `equals` lists the Mermaid types of the blocks, in any order. With `min`, there
  are at least so many blocks, all of the type `each`.
- `diagram_regex`, `diagram_not_regex`: patterns for the lines of `mermaid.lines()`, plus
  `<box> (<class>)` for each box with a class, and `frame <label>` for each frame.
- `change_format`: the rules for the marks, the legend, the edge order, and the size.
- `plain_format`: no marks, colors, start, or legend.
- `block_regex`, `block_not_regex`: patterns for the source of the blocks.
"""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "evals"))
import harness  # noqa: E402
import mermaid  # noqa: E402

EVALS = HERE / "evals.json"
MAX_BOXES = 15
ARROWS = {"+": "-->", "-": "-.->", "": "-->"}
EDGE_COLORS = {"+": "#2da44e", "-": "#cf222e"}
CLASS_COLORS = {"added": "#2da44e", "removed": "#cf222e", "changed": "#d4a72c", "affected": "#e16f24"}
SIGN_CLASSES = {"+": "added", "-": "removed"}
LEGEND_LABELS = {"added": "+ added", "removed": "- removed", "changed": "changed inside",
                 "affected": "affected", "": "not changed"}


def block_type(block):
    source = re.sub(r"\A\s*---\n.*?\n---\n", "", block, flags=re.DOTALL)
    for line in source.splitlines():
        if line.strip() and not line.strip().startswith("%%"):
            return line.split()[0]
    return ""


def is_change(block):
    return bool(re.search(r'"[+-] |classDef|linkStyle|★', block))


def edge_problems(block):
    edges = mermaid.edges(block)
    bad = [f"unquoted label: {e[0][:60]!r}" for e in edges if not e[3]]
    bad += [f"{e[1] or 'unchanged'} edge uses {e[2]}: {e[0][:60]!r}"
            for e in edges if e[2] != ARROWS[e[1]]]
    unread = mermaid.arrow_count(block) - len(edges)
    if unread:
        bad.append(f"{unread} edge(s) without a label or in a chain")
    ranks = [["+", "-", ""].index(e[1]) for e in edges]
    if ranks != sorted(ranks):
        bad.append("edge order is not added, removed, other")
    colors = {}
    for indexes, style in re.findall(r"^ *linkStyle +([\d,]+) +(.*)$", block, re.MULTILINE):
        for index in indexes.split(","):
            colors[int(index)] = style
    for index, e in enumerate(edges):
        expected = EDGE_COLORS.get(e[1])
        if expected and expected not in colors.get(index, ""):
            bad.append(f"edge {index} has no linkStyle with {expected}: {e[0][:60]!r}")
        if not expected and index in colors:
            bad.append(f"unchanged edge {index} has a linkStyle: {e[0][:60]!r}")
    return bad


def box_problems(block):
    bad = []
    boxes = mermaid.nodes(block)
    for label, name in boxes.values():
        sign, _ = mermaid.split_sign(label)
        if SIGN_CLASSES.get(sign, "") != (name if name in SIGN_CLASSES.values() else ""):
            bad.append(f"box {label!r} has the class {name or 'none'}")
    styles = dict(re.findall(r"^ *classDef +(\w+) +(.*)$", block, re.MULTILINE))
    for name in {name for _, name in boxes.values() if name}:
        if CLASS_COLORS.get(name, "unknown class") not in styles.get(name, ""):
            bad.append(f"class {name} does not have the color {CLASS_COLORS.get(name)}")
    if re.search(r"\bfill:", block):
        bad.append("a style has a fill")
    if len(boxes) > MAX_BOXES:
        bad.append(f"{len(boxes)} boxes in one diagram")
    return bad


def legend_problems(block):
    legend = mermaid.LEGEND.search(block)
    if not legend:
        return ["no legend"]
    boxes = [(mermaid.split_sign(label)[0], name) for label, name in mermaid.nodes(block).values()]
    used = {name if name in LEGEND_LABELS else "" for _, name in boxes}
    used |= {SIGN_CLASSES[e[1]] for e in mermaid.edges(block) if e[1]}
    listed = {label for _, label, _ in mermaid.NODE.findall(
        mermaid.FRAME.sub("", legend.group(0)))}
    expected = {LEGEND_LABELS[name] for name in used}
    bad = [f"legend lists {sorted(listed)}, the diagram uses {sorted(expected)}"] if listed != expected else []
    if mermaid.EDGE.search(block[legend.end():]):
        bad.append("an edge is after the legend")
    return bad


def change_problems(blocks):
    if not blocks:
        return ["no diagram"]
    bad = []
    for block in blocks:
        bad += edge_problems(block) + box_problems(block) + legend_problems(block)
    starts = [block.count("★") for block in blocks]
    if not any(starts) or max(starts) > 1:
        bad.append(f"★ in each diagram: {starts}")
    return bad


def described_lines(blocks):
    found = []
    for block in blocks:
        found += mermaid.lines(block)
        found += [f"{mermaid.split_sign(label)[1]} ({name})"
                  for label, name in mermaid.nodes(block).values() if name]
        found += [f"frame {label}" for label in mermaid.frames(block)]
    return "\n".join(found)


def run_check(check, run):
    """Return (passed, evidence)."""
    t, blocks = check["type"], run["blocks"]
    types = [block_type(block) for block in blocks]
    if t == "diagram_types":
        if "min" in check:
            return len(types) >= check["min"] and set(types) == {check["each"]}, f"types: {types}"
        return sorted(types) == sorted(check["equals"]), f"types: {types}"
    if t in ("diagram_regex", "diagram_not_regex"):
        if not blocks:
            return False, "no diagram"
        return harness.regex_check(check, described_lines(blocks), t == "diagram_regex")
    if t in ("block_regex", "block_not_regex"):
        if not blocks:
            return False, "no diagram"
        return harness.regex_check(check, "\n".join(blocks), t == "block_regex")
    if t == "change_format":
        bad = change_problems(blocks)
        return not bad, "ok" if not bad else "; ".join(bad)
    if t == "plain_format":
        marked = [block_type(b) for b in blocks if is_change(b) or mermaid.LEGEND.search(b)]
        return bool(blocks) and not marked, "ok" if blocks and not marked else f"marked: {marked}"
    raise ValueError(f"unknown check type {t}")


def load_run(run_dir):
    run = harness.load_common(run_dir)
    return {**run, "blocks": mermaid.blocks(run["reply"])}


if __name__ == "__main__":
    harness.grade_main(__doc__, EVALS, load_run, run_check)
