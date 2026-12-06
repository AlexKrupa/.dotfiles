# The watch state of a workspace, from the tokens that the herdr plugin `watchd` reports:
# watch_role, watch_stage, watch_status, watch_stack, and watch_conflict.
#
#   in:  the tokens object of a workspace
#   $glyphs: {value: glyph}, the glyph table of the plugin configuration
#
# Pure, like policy.jq, which includes it.

# A role with no watch yet is `started`. The hub watches no PR of its own, so it has no
# `started` stage. Own work with no watch is the usual state, so it has no stage either.
def work_stage:
  if .watch_stage then .watch_stage
  elif .watch_role and .watch_role != "hub" and .watch_role != "author" then "started"
  else "" end;

# The status values, in priority order.
def work_status: .watch_status // "" | split(",") | map(select(. != ""));

# The status values win over a local conflict. With `$all_status` false, the first one only. The
# space after a glyph lets the terminal draw it 2 cells wide.
def work_glyphs($glyphs; $all_status):
  (work_status | if $all_status then . else .[:1] end) as $status
  | [.watch_role // "", (if .watch_stack == "1" then "stack" else "" end), work_stage,
      ($status[] // (if .watch_conflict == "1" then "conflict" else "" end))]
  | map($glyphs[.] // "")
  | map(select(. != "")) | join(" ");
