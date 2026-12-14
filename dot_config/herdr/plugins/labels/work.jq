# The watch state of a workspace, from the tokens that the herdr plugin `watchd` reports:
# watch_role, watch_phase, watch_status, watch_stack, watch_conflict, and watch_kind.
#
#   in:  the tokens object of a workspace
#   $glyphs: {value: glyph}, the glyph table of the plugin configuration
#
# Pure, like policy.jq, which includes it.

def work_phase: .watch_phase // "";

# The status values, in priority order.
def work_status: .watch_status // "" | split(",") | map(select(. != ""));

# The glyphs that each work row has come first, so they stay in the same columns. The first
# status value wins over a local conflict. The space after a glyph lets the terminal draw it 2
# cells wide.
def work_glyphs($glyphs):
  work_status[:1] as $status
  | [.watch_role // "", work_phase,
      ($status[] // (if .watch_conflict == "1" then "conflict" else "" end)),
      (if .watch_stack == "1" then "stack" else "" end),
      (if .watch_kind == "problem" then "problem" else "" end)]
  | map($glyphs[.] // "")
  | map(select(. != "")) | join(" ");
