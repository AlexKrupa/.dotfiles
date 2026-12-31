"""Tests for the format checks of grade.py. No LLM."""
import re
import unittest
from pathlib import Path

import grade

SKILL = (Path(__file__).resolve().parents[1] / "SKILL.md").read_text()
UNITS, TYPES = [b for b in grade.mermaid.blocks(SKILL) if "★" in b]


class ChangeFormatTest(unittest.TestCase):
    def assert_problem(self, block, text):
        self.assertIn(text, "; ".join(grade.change_problems([block])))

    def test_examples_of_the_skill_have_no_problems(self):
        self.assertEqual(grade.change_problems([UNITS]), [])
        self.assertEqual(grade.change_problems([TYPES]), [])

    def test_reply_without_diagram_is_a_problem(self):
        self.assertEqual(grade.change_problems([]), ["no diagram"])

    def test_removed_edge_with_solid_arrow_is_a_problem(self):
        self.assert_problem(UNITS.replace("-.->", "-->"), "- edge uses -->")

    def test_edge_that_the_parser_cannot_read_is_a_problem(self):
        unlabeled = UNITS.replace(' -->|"implementation"| checkout', " --> checkout")
        chained = UNITS.replace('| checkout\n', '| checkout -->|"implementation"| network\n')

        self.assert_problem(unlabeled, "1 edge(s) without a label or in a chain")
        self.assert_problem(chained, "1 edge(s) without a label or in a chain")

    def test_unquoted_label_is_a_problem(self):
        self.assert_problem(UNITS.replace('|"+ api"|', "|+ api|"), "unquoted label")

    def test_wrong_edge_index_in_link_style_is_a_problem(self):
        self.assert_problem(UNITS.replace("linkStyle 2", "linkStyle 3"), "edge 2 has no linkStyle")

    def test_removed_edge_before_added_edge_is_a_problem(self):
        edges = [l for l in UNITS.splitlines() if grade.mermaid.EDGE.search(l)]
        block = UNITS.replace(edges[0], "@").replace(edges[2], edges[0]).replace("@", edges[2])

        self.assert_problem(block, "edge order")

    def test_added_box_without_its_class_is_a_problem(self):
        self.assert_problem(UNITS.replace('payments"]:::added', 'payments"]'), "has the class none")

    def test_other_color_or_fill_is_a_problem(self):
        self.assert_problem(UNITS.replace("#d4a72c", "#ffff00"), "class changed does not have")
        self.assert_problem(UNITS.replace("classDef added ", "classDef added fill:#eee,"), "fill")

    def test_legend_must_list_the_marks_in_use(self):
        self.assert_problem(grade.mermaid.without_legend(UNITS), "no legend")
        self.assert_problem(UNITS.replace('    l4["affected"]:::affected\n', ""), "legend lists")

    def test_legend_lists_a_mark_that_only_an_edge_uses(self):
        block = UNITS.replace('legacy["- :core:legacy"]:::removed', 'legacy[":core:legacy"]')

        self.assertEqual(grade.change_problems([block]), [])

    def test_diagram_needs_one_start(self):
        self.assert_problem(UNITS.replace("★ ", ""), "★")
        self.assert_problem(UNITS.replace('app[":app"]', 'app["★ :app"]'), "★")

    def test_more_than_15_boxes_is_a_problem(self):
        boxes = "".join(f'  x{i}["X{i}"]\n' for i in range(12))

        self.assert_problem(TYPES.replace("  subgraph legend", boxes + "  subgraph legend"), "boxes in one")


class LinesTest(unittest.TestCase):
    def test_describes_edges_boxes_and_frames(self):
        text = grade.described_lines([TYPES])

        for line in ["+ PayUseCase -> PaymentGateway [calls]", "- LegacyBiller (removed node)",
                     "PayUseCase (changed)", "frame + :core:payments"]:
            self.assertIn(line, text.splitlines())
        self.assertNotIn("Legend", text)


class PlainFormatTest(unittest.TestCase):
    def check(self, block):
        return grade.run_check({"type": "plain_format"}, {"blocks": [block]})[0]

    def test_accepts_only_a_diagram_without_marks(self):
        self.assertTrue(self.check('sequenceDiagram\n  A->>B: "call"\n'))
        self.assertFalse(self.check(re.sub("★ ", "", UNITS)))


class TypeTest(unittest.TestCase):
    def test_skips_frontmatter_and_comments(self):
        self.assertEqual(grade.block_type("---\ntitle: x\n---\n%% note\nstateDiagram-v2\n"), "stateDiagram-v2")


if __name__ == "__main__":
    unittest.main()
