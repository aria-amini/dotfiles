---
name: ship
description: Take a PR through review to ready ("full stop") or to merged ("full send"). Use when the user says "full stop" (even as a closing "Full stop.") or "full send", or asks to babysit a PR through review.
---

# Ship

Two escalations past `file-pr`. Never pick one on your own.

- **Full stop:** the PR is green and reviewed. Stop at the merge gate and never
  merge, enable auto-merge, or push to the default branch. Turn off any
  auto-merge already on the PR before you start, and tell the user.
- **Full send:** the same, then merge it and do its Cleanup steps that only
  touch this machine, such as `chezmoi apply` (pull the main checkout first,
  then apply the changed targets). Leave the rest, such as
  `copier update` in apps or a platform workflow run, to the user and list
  them in the report.

Babysitting an existing PR is full stop from step 5. There, the proof is the
checks CI runs on the head, plus proof for each fix you push.

The user is not watching, so the mode runs without further prompts until it
ends. Watcher wakes do most of the work, but some never arrive. In T3 Code,
also keep one backstop `schedule_task` per PR, 20–30 minutes out, that
re-reads its CI, reviews, rate limit, and threads, takes the next step, and
reschedules itself. Delete it when the mode ends or before you ask the user
anything, and set it again when the work resumes. A delegated task that ends
with no result has failed: restart it or report it. A Stop in T3 Code silently
ends every PR watch and delegated task on the thread, and the scheduled tasks
and thread messages that wake you after it don't mention it. So end every turn
that waits on GitHub with `watch_pull_request`, even if you think a watch is
on, and have every retry or backstop prompt you schedule end with it too
while the mode still waits. After a stop, handle the user's message, then,
unless they ended the mode, restart any delegated task the work still needs. Back off from full send to full stop, and
tell the user, if the change grows to touch auth, secrets, user data,
migrations, or production, or cannot be easily reverted.

## Steps

1. **Finish** with the smallest change that works. Fix the case that happened,
   not every case that could.
2. **Prove** every change. See "Proof".
3. **Review** large changes with the `review-loop` skill. Settle any item it
   leaves disputed yourself, and list it in the report.
4. **File** with the `file-pr` skill until CI is green. Add one line to the
   description that says how you proved the change.
5. **Get it reviewed.** See "Review".
6. **Full send:** merge at the merge gate, then do the Cleanup steps.
   **Full stop:** stop at the merge gate.
7. **Report** the PR link, the merge commit or final head, your proof, the
   decisions you made for the user, and any step left for them. For full stop,
   say whether it is ready, waiting only on human approval, or blocked and why.
   Call a PR reviewed only when a reviewer approved its current head. Pushing
   `[review]` fixes doesn't make it reviewed.

Either request lets you use any test method Proof needs without asking first,
even where a project file says to ask, and force-push the PR's branch with
`--force-with-lease` until a reviewer has seen it. Rules about how to test still
apply, the permission covers only this task's tests, and it never bypasses a
harness approval prompt.

## Proof

Proof is evidence you observed in this session. Use the most direct proof:
reproduce the failure and watch the fix pass it; run the checks CI runs; add
one focused test that fails without the fix when the behavior has none. For UI,
the repo's screenshot tests are the proof: update baselines only for intended
changes, and say which ones changed. If you cannot prove a change, ask.

## Review

If the user said to skip CodeRabbit for this PR, skip this paragraph and wait
with `pr-wait --until green`, then for any other review bot to finish.
Otherwise, request a CodeRabbit review with
`@coderabbitai review` as soon as CI is green on the head, and again after
every push, including a base merge, since its approval must be on the head.
Full stop and full send are the request, so don't ask first. Wait with
`file-pr`'s watcher: `watch_pull_request` in T3 (watch again if you
unwatched), `pr-wait --until ready` elsewhere. Never use its autofix or post
probe comments. A cancelled review may only edit CodeRabbit's reply to your
request to "Action not completed" and leave a `skipped` CodeRabbit check, so
the backstop (elsewhere, each check before you wait) re-reads that reply; if it
was cancelled, request again
once, and if that is cancelled too, stop at the gate and report it. When it
is rate limited, schedule the retry in the same turn: add the "available in N
minutes" wait from its newest comment to that comment's `updated_at` and retry
once then (`schedule_task` in T3 Code, one background command that waits
elsewhere). If it is still rate limited, stop at the gate and report it.

Handle every unresolved thread, whenever it was opened, and checks and
comments newer than the latest push. Verify each finding against the
source. Fix real ones in new `[review]` commits, prove each fix before you
push, and request another review until CodeRabbit approves. Dismiss the rest
with a one-line reason that leads with the conclusion and cites the code or
check. Resolve each thread after your reply posts.

Keep the PR at the size the goal needs. Review loops grow a PR one
cheap-looking fix at a time. Decline unneeded tests, guards for edge cases
that do not matter, extra compatibility, and small performance costs; list them
as follow-ups. Prefer the fix that deletes or narrows code. When a finding is
a heuristic edge case, switch to the conservative behavior at once, or decline
with a reason after the second round on the same code. Batch fixes into one
push per review.

Keep up with the base branch: rebase while no reviewer has seen the PR, and
merge the base in after that.

## Merge gate

All true on the latest commit:

- Your proof covers every change in the diff.
- Required checks are green.
- CodeRabbit approved the head, unless the user said to skip it for this PR.
- Other review bots have finished, their findings are fixed or dismissed with
  a reason, and no human review still requests changes.
- The branch is up to date with the default branch and mergeable. A watcher
  wake is news, not a verdict: `watch_pull_request` reports conflicts but not
  BEHIND, so check that yourself.

Right before merging, `git fetch` and check the PR again, and stop the
worktree's services (see "Worktrees" in AGENTS.md). If base commits that
landed after the last green run touch this PR's files, update the branch and
wait for green again. Merge with `gh pr merge --squash` (GitHub deletes the
branch). For a stack, `gh stack merge <pr> --yes --squash` merges every PR
up to `<pr>` in one all-or-nothing step, so check the gate on each one first,
and stop if that range holds a PR this task was not asked to merge. It reads a
bare number as a stack number first, so stop if `<pr>` is also a stack number.
Never use `--admin` or other bypasses.

## Asking the user

Ask only when you cannot continue alone: you cannot prove the change, the gate
cannot pass and you cannot fix it, the next step deletes data, touches
production or anything outside the repo beyond the Cleanup steps full send
allows, closes a PR this task did not supersede, or force-pushes another
branch, the goal is ambiguous, or another PR makes this one obsolete. Decide
everything else yourself and list it in the report.

Use the harness's question tool (`AskUserQuestion` in Claude Code,
`request_user_input` in Codex), with the PR link, the blocker, and the options,
recommended first. A question in a normal message goes unseen. If no tool
answers, leave the PR unmerged and open your final message with the question.
