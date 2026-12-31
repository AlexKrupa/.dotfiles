"""Tests for the report parsers of grade.py. No LLM."""
import unittest

import grade

SECTION = '''
```mermaid
flowchart LR
  checkout[":feature:checkout"] -->|"+ api"| payments["+ :core:payments"]:::added
  payments -->|"+ implementation"| network[":core:network"]
  checkout -.->|"- implementation"| legacy["- :core:legacy"]:::removed
  checkout -->|"implementation"| network
  classDef added stroke:#2da44e,stroke-width:2px
  classDef removed stroke:#cf222e,stroke-width:2px
  linkStyle 0,1 stroke:#2da44e,stroke-width:2px
  linkStyle 2 stroke:#cf222e,stroke-width:2px
```

```
Visibility:
PaymentApi.charge (:core:payments): internal -> public (wider)
```
'''

FIRST_EDGE = (
    'checkout[":feature:checkout"] -->|"+ api"| payments["+ :core:payments"]:::added'
)
THIRD_EDGE = (
    'checkout -.->|"- implementation"| legacy["- :core:legacy"]:::removed'
)
LEGEND = '''  subgraph legend["Legend"]
    direction LR
    l1["+ added"]:::added
    l2["- removed"]:::removed
    l1 ~~~ l2
  end
'''
REPLY = f"Boundary changes:\n{FIRST_EDGE}\n"


class BoundaryTest(unittest.TestCase):
    def test_boundary_lines_lists_edges_nodes_and_text(self):
        lines = grade.boundary_lines(SECTION).splitlines()

        self.assertCountEqual(lines, [
            "+ :feature:checkout -> :core:payments [api]",
            "+ :core:payments -> :core:network [implementation]",
            "- :feature:checkout -> :core:legacy [implementation]",
            ":feature:checkout -> :core:network [implementation]",
            "+ :core:payments (new node)",
            "- :core:legacy (removed node)",
            "Visibility:",
            "PaymentApi.charge (:core:payments): internal -> public (wider)",
        ])

    def test_boundary_lines_ignores_the_legend_and_the_star(self):
        section = SECTION.replace('":feature:checkout"', '"★ :feature:checkout"').replace(
            "  classDef added", LEGEND + "  classDef added")

        self.assertEqual(grade.boundary_lines(section), grade.boundary_lines(SECTION))
        self.assertEqual(grade.boundary_problems(section, section), [])

    def test_valid_section_has_no_problems(self):
        self.assertEqual(grade.boundary_problems(SECTION, REPLY), [])

    def test_removed_edge_before_added_edge_is_a_problem(self):
        section = (
            SECTION.replace(FIRST_EDGE, "@@FIRST@@")
            .replace(THIRD_EDGE, FIRST_EDGE)
            .replace("@@FIRST@@", THIRD_EDGE)
        )

        self.assertNotEqual(grade.boundary_problems(section, section), [])

    def test_removed_edge_with_solid_arrow_is_a_problem(self):
        section = SECTION.replace("-.->", "-->")

        self.assertNotEqual(grade.boundary_problems(section, REPLY), [])

    def test_missing_colors_is_a_problem(self):
        section = "\n".join(l for l in SECTION.splitlines() if "linkStyle" not in l)

        self.assertNotEqual(grade.boundary_problems(section, REPLY), [])

    def test_unquoted_label_is_a_problem(self):
        section = SECTION.replace('|"+ api"|', "|+ api|")

        self.assertNotEqual(grade.boundary_problems(section, section), [])

    def test_reply_without_diagram_is_a_problem(self):
        self.assertNotEqual(grade.boundary_problems(SECTION, ""), [])

    def test_text_only_section_is_valid(self):
        section = SECTION[SECTION.index("```\nVisibility"):]

        self.assertEqual(grade.boundary_problems(section, section), [])

    def test_reply_without_text_lines_is_a_problem_when_diagram_has_no_edge(self):
        section = SECTION.replace(FIRST_EDGE, "").replace(THIRD_EDGE, "").replace(
            '  payments -->|"+ implementation"| network[":core:network"]\n', ""
        ).replace('  checkout -->|"implementation"| network\n', "")

        self.assertIn(
            "final reply does not have the lines", grade.boundary_problems(section, "")
        )


REPORT = """# Review: feat/watch (vs origin/main)

**Verdict:** Fix - `H1`

**Open:** 1 high, 2 medium, 1 low. **Resolved:** 2.

## Findings

| Id  | Status     | Finding                   | Where                      |
| --- | ---------- | ------------------------- | -------------------------- |
| H1  | 👀 open    | Watch stays on            | `kamaji/src/server.rs:135` |
| M1  | ✅ fixed   | No test for the rule      | `kamaji/src/start.rs:29`   |
| M2  | 👀 open    | Key rule is in two places | `kamaji/src/key.rs:64-70`  |
| M3  | 👀 open    | Parser joins `a \\| b`     | `kamaji/src/parse.rs:9`    |
| L1  | 💤 skipped | Unreachable arm           | `kamaji/src/start.rs:55`   |
| L2  | 👀 open    | Vague name `flags`        | `kamaji/src/work.rs:12`    |

## Details

### H1 - Watch stays on

`kamaji/src/server.rs:135`

The command looks only for an author watch.

```diff
### not a heading
- store.unwatch(author_key)
```

**Fix:** end all watches.

**Decide:** end them all, or exit 1?

### M2 - Key rule is in two places

`kamaji/src/key.rs:64-70`

Two files build the key.

**Fix:** call `review_key()`.

### M3 - Parser joins `a | b`

`kamaji/src/parse.rs:9`

The parser joins two cells.

**Fix:** split them.

### L1 - Unreachable arm

`kamaji/src/start.rs:55`

**Skipped:** the match needs the arm.

## Review guide

1. `kamaji/src/server.rs` - `H1`

## Existing problems

- **E1** critical - `src/db/UserRepo.kt:42`

  The search query contains raw user input.

- **E2** low ✅ fixed - `src/db/Db.kt:3`

  The interface has 1 implementation.

## Metadata

- Scope: branch
- Round 1: 99145d9, 4 findings
"""


class ReportTest(unittest.TestCase):
    def problems(self, old="", new=""):
        self.assertIn(old, REPORT)
        return grade.format_problems(REPORT.replace(old, new, 1) if old else REPORT)

    def test_parse_findings_reads_rows_and_blocks(self):
        findings = {f["id"]: f for f in grade.parse_findings(REPORT)}

        self.assertEqual(list(findings), ["H1", "M1", "M2", "M3", "L1", "L2"])
        h1, m2 = findings["H1"], findings["M2"]
        self.assertEqual((h1["section"], h1["status"], h1["file"], h1["start"]),
                         ("high", "👀 open", "kamaji/src/server.rs", 135))
        self.assertEqual((m2["start"], m2["end"]), (64, 70))
        self.assertIn("end all watches", h1["text"])
        self.assertIn("not a heading", h1["block"])
        self.assertIsNone(findings["M1"]["block"])
        self.assertIsNone(findings["L2"]["block"])

    def test_parse_findings_keeps_an_escaped_pipe_in_the_title(self):
        self.assertEqual(grade.parse_findings(REPORT)[3]["title"], "Parser joins `a | b`")

    def test_parse_findings_without_a_table_is_empty(self):
        self.assertEqual(grade.parse_findings("## Findings\n\nNo findings.\n"), [])

    def test_parse_existing_reads_severity_status_and_text(self):
        first, second = grade.parse_existing(REPORT)

        self.assertEqual((first["id"], first["section"], first["file"], first["start"]),
                         ("E1", "critical", "src/db/UserRepo.kt", 42))
        self.assertIn("raw user input", first["text"])
        self.assertEqual((second["section"], second["status"]), ("low", "✅ fixed"))

    def test_valid_report_has_no_problems(self):
        self.assertEqual(self.problems(), [])

    def test_unknown_status_is_a_problem(self):
        self.assertTrue(self.problems("👀 open    | Watch", "🔥 open    | Watch"))

    def test_wrong_counts_are_a_problem(self):
        self.assertTrue(self.problems("2 medium", "3 medium"))
        self.assertTrue(self.problems("**Resolved:** 2.", "**Resolved:** 1."))

    def test_counts_line_without_open_findings_is_exact(self):
        fixed = [{"section": "high", "status": "✅ fixed"}]

        self.assertEqual(grade.counts_line(fixed), "**Open:** none. **Resolved:** 1.")

    def test_verdict_that_does_not_match_the_findings_is_a_problem(self):
        self.assertTrue(self.problems("Fix - `H1`", "Merge"))
        self.assertTrue(self.problems("Fix - `H1`", "Fix - `M2`"))

    def test_open_finding_without_a_block_is_a_problem(self):
        self.assertTrue(self.problems("### M2 - Key rule is in two places", "M2"))

    def test_block_for_a_fixed_finding_is_a_problem(self):
        block = "### M1 - No test\n\n`kamaji/src/start.rs:29`\n\nx\n\n**Fix:** y\n\n### M2 -"

        self.assertTrue(self.problems("### M2 -", block))

    def test_block_for_an_open_low_finding_needs_a_decision(self):
        block = "### L2 - Vague name\n\n`kamaji/src/work.rs:12`\n\nx\n\n**Fix:** y\n\n"

        self.assertTrue(self.problems("## Review guide", block + "## Review guide"))
        self.assertEqual(
            self.problems("## Review guide", block + "**Decide:** z?\n\n## Review guide"), [])

    def test_block_without_its_parts_is_a_problem(self):
        self.assertTrue(self.problems("**Fix:** end all watches.", ""))
        self.assertTrue(self.problems("**Skipped:** the match needs the arm.", "**Fix:** z"))
        self.assertTrue(self.problems("### H1 - Watch stays on\n\n`kamaji/src/server.rs:135`",
                                      "### H1 - Watch stays on"))

    def test_row_out_of_severity_order_is_a_problem(self):
        rows = REPORT.splitlines()
        high = next(l for l in rows if l.startswith("| H1"))
        low = next(l for l in rows if l.startswith("| L2"))
        report = REPORT.replace(high, "@").replace(low, high).replace("@", low)

        self.assertTrue(grade.format_problems(report))

    def test_existing_problem_with_a_bad_line_or_order_is_a_problem(self):
        self.assertTrue(self.problems("- **E1** critical -", "- **E1** urgent -"))
        self.assertTrue(self.problems("- **E1** critical -", "- **E1** low -\n\n- **E3** high -"))


class StructureTest(unittest.TestCase):
    def test_parse_structure_finds_section(self):
        self.assertEqual(
            grade.parse_structure("## Structure changes\n\nx\n## Findings\n"), "\nx\n"
        )
        self.assertIsNone(grade.parse_structure("## Findings\n"))


if __name__ == "__main__":
    unittest.main()
