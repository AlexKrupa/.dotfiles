# The rows of the spaces panel, and the slot of each top-level row for `switch.sh`.
#
#   in:  the workspaces of `herdr api snapshot`
#   out: [{workspace, slot}] in sidebar order. `slot` counts the top-level rows from 1: a
#        checkout, a workspace outside a repo, or a worktree with no open checkout. A worktree
#        under its checkout has no slot.
#
# Pure, like policy.jq, which includes it.

def linked: .worktree.is_linked_worktree == true;

# herdr appends a new worktree to the end of its list, but the sidebar puts it under its
# checkout.
def space_rows:
  sort_by(.number) as $list
  | ($list | map(select(linked | not) | .worktree.repo_key // empty)) as $checkouts
  | [ $list[]
      | select(linked and (.worktree.repo_key as $k | any($checkouts[]; . == $k)) | not) ]
  | to_entries
  | map({workspace: .value, slot: (.key + 1)},
        ((.value | select(linked | not) | .worktree.repo_key // empty) as $k
         | $list[] | select(linked and .worktree.repo_key == $k)
         | {workspace: ., slot: null}));
