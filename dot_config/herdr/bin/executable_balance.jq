# Functions that walk a tab's layout tree. Input is a layout.export response, except for
# last_pane. Include:
#
#   jq -L "$(dirname "$0")" 'include "balance"; ...'

def root: [.. | objects | select(has("root")) | .root] | first;

# A path is an array of booleans (API schema: LayoutSetSplitRatioParams): false
# selects `first`, true selects `second`. The root split is [].
def node($p): reduce $p[] as $b (.; if $b then .second else .first end);

def pathto($id):
  if .type == "pane" then (if .pane_id == $id then [[]] else [] end)
  else ((.first | pathto($id)) | map([false] + .))
     + ((.second | pathto($id)) | map([true] + .)) end;

# An emulator pane of android-tui. It keeps its width, and the other slots of its run share the rest.
def emulator: .type == "pane" and .label == "android-tui";

# The width of each emulator pane as a share of the tab, by pane ID. $width is the share of this node.
def emulator_widths($width):
  if .type == "pane" then (if emulator then {(.pane_id): $width} else {} end)
  elif .direction == "right" then
    .ratio as $ratio
    | (.first | emulator_widths($width * $ratio))
      + (.second | emulator_widths($width * (1 - $ratio)))
  else (.first | emulator_widths($width)) + (.second | emulator_widths($width)) end;

def emulator_widths: root | emulator_widths(1);

# Slots on one axis: nested splits of the same direction add up, anything else
# counts as one. Counting leaf panes instead would give the left column of
# `a | (b / c / d)` a quarter of the width instead of a half.
#
# An emulator pane in a row is no slot: `fixed` is the total width of these panes.
def sides($d; $widths):
  if .type == "split" and .direction == $d then
    (.first | sides($d; $widths)) as $a
    | (.second | sides($d; $widths)) as $b
    | {slots: ($a.slots + $b.slots), fixed: ($a.fixed + $b.fixed)}
  elif $d == "right" and emulator then {slots: 0, fixed: $widths[.pane_id]}
  else {slots: 1, fixed: 0} end;

# The share of the first side in a split that is $width wide.
def target($widths; $width):
  .direction as $d
  | (.first | sides($d; $widths)) as $a
  | (.second | sides($d; $widths)) as $b
  | ($a.slots + $b.slots) as $slots
  | ($a.fixed + $b.fixed) as $fixed
  | if $fixed == 0 then $a.slots / $slots
    elif $slots > 0 and $fixed < $width then
      ($a.fixed + $a.slots * ($width - $fixed) / $slots) / $width
    elif $slots == 0 and (($width - $fixed) | fabs) < 0.000001 then $a.fixed / $fixed
    # A row of only emulator panes stays as it is, and so does a row that is too narrow for them.
    else .ratio end;

# `<path> <ratio>` per split that is not already at its target. A ratio of 0.5
# everywhere does not equalize panes: for `a | (b | c)` it gives 50/25/25, while
# slot weighting gives 33/33/33.
#
# The server keeps ratios as f32 and returns 1/3 as 0.33333331. The comparison
# needs a tolerance. With an exact comparison, every press rewrites every split.
def ratios($p; $dir; $widths; $width):
  if type == "object" and .type == "split" and ($dir == "" or .direction == $dir) then
    target($widths; $width) as $r
    | (if .direction == "right" then [$width * $r, $width * (1 - $r)] else [$width, $width] end)
      as [$first, $second]
    | (select(((.ratio - $r) | fabs) > 0.000001) | "\($p | tojson) \($r)"),
      (.first  | ratios($p + [false]; $dir; $widths; $first)),
      (.second | ratios($p + [true]; $dir; $widths; $second))
  else empty end;

# The width of the node at $p as a share of the tab.
def width_at($p):
  if $p == [] then 1
  else
    (if .direction == "down" then 1 elif $p[0] then 1 - .ratio else .ratio end)
    * (if $p[0] then .second else .first end | width_at($p[1:]))
  end;

# The group is the unbroken run of $dir splits that ends at $path. A run further
# up is another group. If the parent of a node splits the other way, the node is
# in no run and nothing moves. $path is a pane for the split key, and the
# collapsed split for the close key.
#
# $widths has the widths that emulator panes must get, if they differ from now.
def equalize_at($path; $dir; $widths):
  root as $root
  | (emulator_widths + $widths) as $widths
  | [range(0; $path | length) as $i | ($root | node($path[0:$i]) | .direction)] as $up
  | ($up | length) as $n
  | (first(range($n; 0; -1) | select($up[. - 1] != $dir)) // 0) as $top
  | ($root | width_at($path[0:$top])) as $width
  | $root | node($path[0:$top]) | ratios($path[0:$top]; $dir; $widths; $width);

def equalize_at($path; $dir): equalize_at($path; $dir; {});

# $dir "" is the whole tab, both axes.
def equalize($pane; $dir):
  if $dir == "" then emulator_widths as $widths | root | ratios([]; ""; $widths; 1)
  else (root | pathto($pane) | first) as $path
    | if $path == null then empty else equalize_at($path; $dir) end
  end;

# For a $pane that was just split. An emulator pane gets back the width it had before the split.
def equalize_split($pane; $dir):
  root as $root
  | ($root | pathto($pane) | first) as $path
  | select($path != null and ($path | length) > 0)
  | equalize_at($path; $dir; {($pane): ($root | width_at($path[0:-1]))});

# `<direction> <path>`: the split that closing $pane collapses, and its path.
# Closing hoists the other side into that spot, so the path still leads to the
# group afterwards.
def close_target($pane):
  root as $root
  | ($root | pathto($pane) | first) as $path
  | select($path != null and ($path | length) > 0)
  | "\($root | node($path[0:-1]) | .direction) \($path[0:-1] | tojson)";

# Input is a `herdr tab list` response. True if $tab has one pane and is the
# only tab of its workspace: closing that pane also closes the workspace.
def last_pane($tab):
  .result.tabs as $tabs
  | ([$tabs[] | select(.tab_id == $tab)] | first) as $self
  | $self != null and $self.pane_count == 1
    and ([$tabs[] | select(.workspace_id == $self.workspace_id)] | length) == 1;
