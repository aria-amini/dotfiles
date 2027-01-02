---
name: review-loop
description: Have a reviewer subagent review a change, answer its findings, and repeat until it approves. Use when the user says "review loop" or asks for a second opinion on a change.
---

# review-loop

Make a change more correct before (or sometimes after) it becomes a PR, without
letting the review grow it. The reviewer advises; you decide. Push back with
evidence, and never agree just to end the loop.

## Limits

- One reviewer, on the latest Claude Fable unless the user named another model.
  It starts no subagents. If that model can't run, report it; don't substitute.
- Three reviewers at once when round 1 covers a whole change that is risky: it
  touches sign-in, permissions, private or saved data, migrations, or rules that
  several features or apps share. Give all three the same brief, and don't tell
  them about each other. Two run on Fable, and one on Codex's strongest model
  through `delegate_task`, told to start no subagents. If one can't run or
  returns nothing, say so and go on without it, as long as
  one on Fable answered. Later rounds, and reviews of
  fixes alone, go back to one reviewer on Fable.
- 3 rounds at most.
- Round 1 covers the whole change. Later rounds cover only open findings and
  code changed since, plus the whole flow that code touches. Stop early when a
  round returns only nits; fixing a nit, comment, or doc, or deleting a
  low-value test, needs no new round.
- Don't edit the reviewed files while a review runs, and don't push during the
  loop. A timeout, an error, or a spent budget is not approval.

## Brief

Cover the change from the merge base to the working tree, untracked files
included and unrelated changes left out. Run the checks first and don't send
code they show is broken. The reviewer starts with no context, so give it:

- The repo path, base SHA, and exact diff command, the same one every round.
- The intent and what is out of scope, in a sentence or two, and the check
  results.
- The job: assume the change is broken and try to prove it. Find bugs, broken
  callers, mismatches with the intent, and anything unproven that could break in
  production. For each stateful flow, look for a sequence that breaks it:
  overlapping saves, a failure partway, leaving and coming back, undo, repeats.
  For anything that reads or writes someone's data, ask whether one user can see
  or change another's.
  Each finding needs evidence: the code path, or the exact steps and the wrong
  result. Name every place the same bug occurs, not just the first.
- Also flag code, guards, or low-value tests the intent does not need (say
  whether to delete, trim, or fold). Ask for a test only when naming the
  realistic regression and why existing checks miss it. Skip style. Read only:
  no edits, commits, or comments.
- The severities. `blocker`: the intended case is wrong. `should`: a real bug
  callers will hit, within the intent, or any sequence normal use can reach,
  however rare, where the change loses or corrupts state. `nit`: everything
  else, including other code paths, rare cases, small performance costs, extra
  compatibility, and bare "add a test" asks.
- The reply: `APPROVE` or `CHANGES`, then findings with stable ids, a severity,
  `file:line`, the claim, and a suggested fix.
- In later rounds, each earlier finding with your answer and evidence. Ask for
  `resolved` or `still open` on each.

## Answer

With several reviewers, wait for all of them, then merge duplicates into one list
and fix it as one batch. Agreement isn't proof, and a finding only one of them
made can be real.

Check each finding and its severity against the code yourself, whatever label it
came with. Fix real ones with the smallest change, preferring to delete or
narrow over a new lock, cache, helper, or option, and prove each fix. Keep a
test only if it clears the repo's testing bar. Decline nits, and out-of-scope
findings the change did not cause, in one line and list them as follow-ups. If
the review grew the diff, cut before the next round.

## Finish

Done means `APPROVE` on the current diff with nothing you still doubt. If an
item stays disputed after two replies or the budget ends, show both sides in a
few lines and let the user decide.

Report the rounds, the models, what the reviewer changed, the diff size before
and after, and what you declined and why. If the loop covered a PR's whole
change, put this line in its description, whatever the verdict, and update it
after a later loop. The SHA is the commit the loop ended on, with its fixes in:

`Reviewed with review-loop at <short SHA>: <N> rounds with <models>. Reviewer verdict: <approved, or what the reviewer still disputes>`
