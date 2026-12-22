---
name: modernize
description: Bring an old PR up to date and decide whether it should still exist. Use when asked to rebase an old PR or to "modernize" one.
---

# Modernize

Modernize the idea, not just the branch. A clean rebase doesn't prove the PR
still belongs.

Modernizing allows rebasing the PR's branch and pushing it with
`--force-with-lease` against the pre-rebase head SHA. Never merge the PR,
close it, retarget it, or comment unasked. Work in this task's worktree, or a
new detached one if that is dirty; never in another thread's.

## Check for drift

Fetch the base and the PR head, record the head SHA, and check that your branch
contains it, or the push would drop commits. Read the PR's goal, reviews, and
full diff, and what landed on the base since the PR diverged, merged and open
PRs included:

- Was the problem already solved or replaced?
- Did APIs, types, schemas, or ownership boundaries change?
- Was the touched code deleted, moved, or deliberately simplified?
- Would landing this restore old behavior, or add a second way to do one
  thing?

## Decide before pushing

- **MODERNIZE:** the goal and shape still fit. Rebase, or merge the base in if a
  reviewer has seen the PR and the user didn't ask for a rebase. Resolve
  conflicts to keep both the PR's intent and newer invariants (reconsider if a
  conflict reveals a design clash), check `git range-diff` and the final diff,
  run focused checks, and push.
- **REWORK:** the goal holds, but a mechanical rebase keeps the wrong design.
  Describe the smallest rewrite and stop, unless rework was asked for.
- **CLOSE:** superseded, obsolete, or not worth it. Cite the evidence and stop.

## Report

Lead with `MODERNIZE`, `REWORK`, or `CLOSE` and why. Then the PR link, the base
changes that matter, rebase, push, and check results, and the decision or
unverified gap that remains.
