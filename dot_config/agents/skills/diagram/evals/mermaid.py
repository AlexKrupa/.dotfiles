"""Parse Mermaid flowcharts in the form that the `diagram` skill writes. Several graders use it."""
import re

EDGE = re.compile(
    r'(\w+)(?:\["[^"]*"\])?(?::::\w+)?\s*(-->|-\.->)\s*\|("?)([^|"]*)\3\|\s*(\w+)'
)
FRAME = re.compile(r'^ *subgraph +(\w+)(?: *\["([^"]*)"\])?.*$', re.MULTILINE)
ARROW = re.compile(r"-->|-\.->|==>|---")
NODE = re.compile(r'(\w+)\["([^"]*)"\](?::::(\w+))?')
SIGNED = re.compile(r"([+-]) (.*)")
LEGEND = re.compile(r"^ *subgraph legend\b.*?^ *end$\n?", re.DOTALL | re.MULTILINE)
START = "★ "


def blocks(md):
    """Return the text of each `mermaid` block."""
    return re.findall(r"```mermaid\n(.*?)```", md, re.DOTALL)


def without_legend(block):
    return LEGEND.sub("", block)


def split_sign(label):
    m = SIGNED.fullmatch(label.strip())
    sign, name = (m.group(1), m.group(2)) if m else ("", label.strip())
    return sign, name.removeprefix(START)


def frames(block):
    """Return the label of each frame, without the legend."""
    return [label or i for i, label in FRAME.findall(without_legend(block))]


def nodes(block):
    """Return {id: (label, class)} for each box, without the frames and the legend."""
    found = {}
    for i, label, name in NODE.findall(FRAME.sub("", without_legend(block))):
        found[i] = (label, name)
    for i, name in re.findall(r"^ *class +(\w+(?:,\w+)*) +(\w+)", block, re.MULTILINE):
        for one in i.split(","):
            if one in found:
                found[one] = (found[one][0], name)
    return found


def edges(block):
    """Return (line, sign, arrow, quoted, source, target, kind) for each edge with a label."""
    names = {i: split_sign(label)[1] for i, (label, _) in nodes(block).items()}
    found = []
    for line in (l.strip() for l in without_legend(block).splitlines()):
        m = EDGE.search(line)
        if not m:
            continue
        source, arrow, quote, label, target = m.groups()
        sign, kind = split_sign(label)
        found.append((line, sign, arrow, bool(quote), names.get(source, source),
                      names.get(target, target), kind))
    return found


def arrow_count(block):
    """Return the number of arrows, also those that `edges` cannot read."""
    return len(ARROW.findall(re.sub(r'"[^"]*"', "", without_legend(block))))


def lines(block):
    """Return one line for each edge, for example `+ :app -> :core:sync [api]`, and one for each
    added or removed box, for example `+ :core:sync (new node)`."""
    found = [f"{sign + ' ' if sign else ''}{source} -> {target} [{kind}]"
             for _, sign, _, _, source, target, kind in edges(block)]
    for label, _ in nodes(block).values():
        sign, name = split_sign(label)
        if sign:
            found.append(f"{sign} {name} ({'new' if sign == '+' else 'removed'} node)")
    return found
