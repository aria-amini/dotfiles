---
name: ship
description: Take a PR through review to ready ("full stop") or to merged ("full send"). Use when the user says "full stop" (even as a closing "Full stop.") or "full send", or asks to babysit a PR through review or to clean up after one merges.
---

# Ship

Two escalations past `file-pr`. Never pick one on your own.

- **Full stop:** the change is finished, proven, green, and reviewed. Stop at
  the merge gate: never merge, enable auto-merge, or push to the default
  branch. If auto-merge is already on, turn it off first and tell the user.
- **Full send:** the same, then merge it and do the PR's Cleanup steps that only
  touch this machine, such as `chezmoi apply` (pull the main checkout first).
  Leave the rest, such as `copier update` in apps or a platform workflow run,
  to the user. Back off to full stop, and tell the user, if the change grows to
  touch auth, secrets, user data, migrations, or production, or cannot be
  easily reverted.

Babysitting an existing PR is full stop from "Review" on. Its proof is the
checks CI runs on the head, plus proof for each fix you push.

Finish with the smallest change that works: fix the case that happened, not
every case that could.

Either request lets you use any test method this task's proof needs, even where
a project file says to ask first, and force-push the PR's branch with
`--force-with-lease` until a reviewer has seen it. Rules about how to test
still apply, and neither request bypasses a harness approval prompt.

## Proof

Proof is evidence you observed in this session. Use the most direct kind:
reproduce the failure and watch the fix pass it, run the checks CI runs, or run
a throwaway test that fails without the fix and passes with it. For UI, the
repo's screenshot tests are the proof: update baselines only for intended
changes, and say which ones changed.

Proof is not a permanent test. Commit a test only if it clears the repo's
testing bar (if it states none: the test catches a realistic regression that
existing checks miss), and delete throwaway ones, so review rounds don't pile
up tests. Record the proof in the PR's Verification section (see `file-pr`).

## Pushback

When the user pushes back on an open PR (disagrees, asks for changes, or
questions the diff), first convert it to a draft (`gh pr ready <pr> --undo`)
and prefix its title with `WIP:`, so nothing merges it mid-discussion. If it has
already merged or closed, stop and say so. Once the change is resolved and
pushed, undo both so CI and review run again. If you answered or disagreed
instead of making the change, leave both on until the user replies.

## Waiting in T3 Code

The user is not watching, some wakes never arrive, and a Stop silently ends
every PR watch and delegated task on the thread. So while the mode waits on
GitHub:

- End every turn, and every prompt you schedule, with `watch_pull_request`, even
  if you think a watch is on.
- Keep one backstop `schedule_task` per PR, 20–30 minutes out, that re-reads its
  CI, reviews, rate limit, and threads, takes the next step, and reschedules
  itself. Delete it when the mode ends or before you ask the user anything, and
  set it again when the work resumes.
- After a Stop, handle the user's message, then restart any delegated task the
  work still needs, unless they ended the mode. A delegated task that ends with
  no result has failed.

## Review

Every PR needs a local review first, even one that skips CodeRabbit. `file-pr`
runs it, so if the description has no `Reviewed with review-loop` line, such as
on a PR you were handed, run `review-loop` on the whole change now. If the PR's
own diff changed behavior after the commit that line names, run it on that.

Don't run it again because rounds ran out: settle what is left yourself, by
fixing and proving it or declining it with evidence. If a real bug stays open,
stop at the gate and report it.

Skip CodeRabbit on a PR that the repo's `AGENTS.md`, as it stands on the default
branch, says doesn't need it. On one where it says CodeRabbit is advisory,
follow "Advisory CodeRabbit" below. On any other, request a review with
`@coderabbitai review` as soon as CI is green on the head, and again after every
push, including a base merge: its approval must be on the head. Full stop and
full send are the request, so don't ask first. Outside T3 Code nothing reports
reviews, so re-read them yourself. Never use its autofix or post probe comments.

- **Rate limited:** in the same turn, schedule one retry for the "available in N
  minutes" in its newest comment, counted from that comment's `updated_at`.
- **Cancelled:** it may only edit its reply to your request to "Action not
  completed" and leave a `skipped` check, so re-read that reply while you wait.
  Request the review once more.
- **Limited or cancelled again:** stop at the gate and report it.
- **The repo or the user said to skip CodeRabbit:** wait for any other review
  bot, and for CI unless a local command takes its place.

**Advisory CodeRabbit:** request one review. Fix its real critical and major
findings before merging, and list the rest as follow-ups. Request a second and
last review only if the first found a real critical or major bug, or you fixed
something in server code, data or sign-in. Wait for each review you request, but
not for approval. The cases above don't apply: if it is rate limited, cancelled
or skips the PR, tell the user and let them choose whether to wait.

Handle every unresolved thread, whenever it was opened, and checks and comments
newer than the latest push. Verify each finding against the source. Fix real
ones in `[review]` commits, prove each fix, and push once per review. Dismiss
the rest with a one-line reason that leads with the conclusion and cites the
code or check, with no secrets or private details. Resolve each thread after
your reply, and after the push if you fixed it.

Before pushing fixes that change behavior, put the batch through `review-loop`
with the pushed head as its base, covering the whole flow each fix touches. A
bug caught here saves another CodeRabbit round. Settle disputed items yourself;
if the loop can't run or a real bug stays open, stop at the gate and report it.

Review loops grow a PR one cheap-looking fix at a time. Prefer the fix that
deletes or narrows code. Decline unneeded tests (cite the repo's testing bar),
guards for edge cases that don't matter, extra compatibility, and small
performance costs, and list them as follow-ups. When a finding is a heuristic
edge case, switch to the conservative behavior at once, or decline after the
second round on the same code.

## Merge gate

All true on the latest commit:

- Your proof covers every change in the diff.
- Required checks are green. Where the repo's `AGENTS.md`, as it stands on the
  default branch, has a local command take CI's place for a PR to this base, that
  command passed on this commit instead, and CI isn't red on the default branch
  unless this PR is the fix.
- `review-loop` has covered the whole change and every later change in behavior,
  except fixes you proved after its rounds ran out, and no real bug is left open.
- CodeRabbit approved the head, unless the repo or the user said to skip it for
  this PR. Where it is advisory, the reviews you requested have finished, or
  the user said not to wait, and no
  real critical or major finding is open.
- Other review bots have finished, their findings are fixed or dismissed, and
  no human review still requests changes.
- The branch is mergeable and up to date with the default branch.
  `watch_pull_request` reports conflicts but not BEHIND, so check that yourself.

Right before merging, fetch, check the gate again, stop the worktree's services,
and copy out untracked files you still need (see "Cleanup"). If base commits
that landed after the last green run touch this PR's files, merge the base in
and wait for green, or run the local command, again. Squash-merge, and never use `--admin` or another
bypass.

For a stack, `gh stack merge <pr> --yes --squash` merges every PR up to `<pr>`
in one all-or-nothing step, so check the gate on each one, and stop if that
range holds a PR this task was not asked to merge. It reads a bare number as a
stack number first, so stop if `<pr>` is also a stack number.

## Cleanup

When work merges or is dropped:

- Stop the worktree's services: `pitchfork stop dev`, plus
  `vp run compose:down` if it has Docker services.
- Copy out untracked files you still need first. T3 Code removes its own
  worktrees after a merge; remove `wt` ones (`wt remove`) and local branches you
  made. `mise run repo-prune` clears merged ones in every repo.
- Close a PR your task superseded, with a comment linking its replacement, and
  delete its branch. If it was in a stack, repair the stack as `file-pr` says.
- Tell the user about a PR of yours that can't merge, and offer to close it. A
  stacked PR merged into a base other than the default branch never reached the
  default branch; tell them that too.

## Asking and reporting

Ask only when you cannot continue alone: you cannot prove the change or pass
the gate, the goal is ambiguous, another PR makes this one obsolete, or the next
step deletes data, touches production or anything outside the repo beyond the
Cleanup steps full send allows, closes a PR this task did not supersede, or
force-pushes another branch. Use the harness's question tool, with the PR link, the blocker,
and the options, recommended first; a question in a normal message goes unseen.
If nothing answers, leave the PR unmerged and open your final message with the
question.

Report the PR link, the merge commit or final head, your proof, the decisions
you made for the user, follow-ups, and any step left for them. For full stop,
say whether it is ready, waiting only on human approval, or blocked and why.
Call a PR reviewed only when a reviewer approved its current head.
