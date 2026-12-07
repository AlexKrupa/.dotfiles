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


class StructureTest(unittest.TestCase):
    def test_parse_structure_finds_section(self):
        self.assertEqual(
            grade.parse_structure("## Structure changes\n\nx\n## Findings\n"), "\nx\n"
        )
        self.assertIsNone(grade.parse_structure("## Findings\n"))


if __name__ == "__main__":
    unittest.main()
