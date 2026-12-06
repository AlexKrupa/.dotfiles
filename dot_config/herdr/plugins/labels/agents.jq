# The agents panel: repo groups, indented worktrees, and the rank that orders the panel.
#
# Pure, like policy.jq, which includes it.

# No binding reaches a 10th row, so those stay bare. No bullet either: herdr puts its own
# separator between the tokens of a sidebar row.
def slot: if . <= 9 then tostring else "" end;

# Every agent in panel order, with what its rows need. A group is one repo: its checkout and
# every linked worktree share `repo_key`. A workspace outside a repo is a group of its own,
# and so is an agent whose workspace the snapshot does not list yet.
def agent_rows($s):
  ($s.workspaces // [] | map({key: .workspace_id, value: .}) | from_entries) as $ws
  | [ ($s.agents // [])[]
      | ($ws[.workspace_id] // {}) as $w
      | { pane_id, workspace_id,
          tokens: (.tokens // {}),
          title: (.tokens.session // .terminal_title_stripped // "" | gsub("[\t\r\n]"; " ")),
          seq: (.state_change_seq // 0),
          family: ($w.worktree.repo_key // ("workspace:" + .workspace_id)),
          child: ($w.worktree.is_linked_worktree // false),
          repo: ($w.worktree.repo_name // "") } ]
  | group_by(.family)
  | map(group_by(.workspace_id)
        | map(sort_by(-.seq, .pane_id))
        # The checkout heads its group. Worktrees follow, the most recent first.
        | sort_by((if .[0].child then 1 else 0 end), -.[0].seq, .[0].workspace_id)
        | add
        | (any(.[]; .child | not)) as $parent
        | length as $n
        | to_entries
        # A worktree whose checkout runs no agent: the repo name heads the group instead.
        | map(.value + { last: (.key == $n - 1),
                         header: (.value.child and ($parent | not) and .key == 0) }))
  | sort_by(-(map(.seq) | max), .[0].family)
  | add // []
  | to_entries
  | map(.value + {rank: (.key + 1)});

# A token value as herdr stores it. A value that differs from the stored one is written
# again on every sweep.
def herdr_text: gsub("[\u0000-\u001f\u007f-\u009f]"; "") | trim | .[0:80] | trim;

# The name of an agent pane in its tab label and on its border: the session title of the
# sidebar row, or else the agent name. The terminal title of an agent is its own product name.
def agent_label:
  (.tokens.session // "" | gsub("[\t\r\n]"; " ") | herdr_text) as $session
  | if $session == "" then .agent else $session end;

# Every token this plugin owns on an agent pane. Empty means clear.
def wanted:
  (.title | herdr_text) as $title
  | { ord: ("00" + (.rank | tostring))[-3:],
      rank: (.rank | slot),
      group_parent: (if .header then .repo else "" end),
      idx: "",
      work: "",
      # The tree line is on the title row only: on the name row, herdr puts ` · ` between
      # the line and the state icon.
      title: (if .child | not then $title
              else (if .last then "└" else "│" end)
                   + (if $title == "" then "" else " " + $title end)
              end) };

# One line per pane with any token to change, so watch.sh makes one call for it. Only
# differing tokens, so a write does not feed its own event back as more work.
def pane_line:
  . as $r
  | [ wanted | map_values(herdr_text) | to_entries[]
      | select(.value != ($r.tokens[.key] // "")) ]
  | select(length > 0)
  | ["pane", $r.pane_id] + map("\(.key)=\(.value)")
  | join("\t");
