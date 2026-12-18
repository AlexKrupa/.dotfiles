# exec review phase

This session starts with only a plan path or a spec path. The review skill gets its inputs from
the plan, the spec in its `**Spec:**` line or the spec path, the open findings of a plan execution,
and the branch diff. Thus the review does not need the session that wrote the code.

The review skill and the draft skill are the values of `review` and `pr-draft` in
`~/.config/agents/workflow/<adapter>/phases.toml`, with `<adapter>` from
`watchd config get workflow.adapter`. The defaults are `review-me` and `draft-pr`. Resolve each
with `watchd config get skills.<skill>`, then run the skill that it prints with the Skill tool. If
the Skill tool refuses it, read its `SKILL.md` under `~/.config/agents/skills/` and follow it.

1. With a spec path, or with no `open-findings.sh` in the adapter folder, skip this step. Run
   `~/.config/agents/workflow/<adapter>/open-findings.sh '<plan path>'`, with `<adapter>` from
   `watchd config get workflow.adapter`.
   The first output line is the plan workspace of the execution. The second line is the open
   findings file: the deferred findings and the rulings of the execution ledger. If the plan has
   no workspace, the output is empty. If the ledger has no such lines, the second line is
   missing.
2. Run the review skill in auto mode in this session, with the plan or spec path and the open
   findings path. If the plan has a `## Branches` section, first check out the last branch of the
   section. Also use stack mode, with the first branch of the section as the bottom branch.
3. If the review verdict is "ready to push", run the draft skill. If it needs the user's decision,
   or the validation failed, stop. After the user answers and the fixes are in, run the draft
   skill. With a `## Branches` section, run the draft skill once for each branch, bottom first.
   Check out each branch before its run. Check out the top branch at the end.
4. If the draft skill stops at its preflight (no git repo, mainline branch), end with the review
   reply.
5. If step 1 printed an open findings file, list each of its `Ruling:` lines in the final reply,
   under "Rulings of the execution", word for word. The execution session made these decisions for
   the user, and its reply is gone after the clear.
6. If the plan or the spec has a `## Deviations` section, list its lines in the final reply, under
   "Deviations from the plan", word for word.
7. After step 3 or step 4 ends the review, delete the plan workspace with `rm -rf '<workspace>'`.
   Delete only the path of step 1. If step 1 printed no workspace, skip this step. If the review
   stops for the user, keep the workspace.
