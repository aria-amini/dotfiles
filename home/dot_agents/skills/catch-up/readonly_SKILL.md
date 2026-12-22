---
name: catch-up
description: Get the user back into an old thread, either dropping work that is no longer needed or modernizing it and summarizing where it stands. Use when the user says "catch up" or "catch me up".
---

# Catch up

Get the user back into flow on an old thread with little effort on their part,
or clear it out if the work is no longer needed.

"Catch up" allows, without asking, closing this thread's own PRs and issues,
updating its branch with `modernize`, cleaning up what this task started, and
settling the thread. Never merge a PR, and never close a PR or issue this
thread didn't open.

## Is it still needed?

Fetch, then check live GitHub and the current default branch:

- Did our PR already merge or close?
- Does the problem still exist on the default branch, or was it fixed,
  removed, or made obsolete?
- Did another PR or thread already get further, with a merged fix or a more
  complete PR?
- Is it still worth the user's attention?

Drop only on clear evidence. When it's borderline, continue.

## Drop

1. **Close** this thread's open PRs and the issues it opened, each with a
   one-line reason that links any PR replacing it. Leave a shared issue open
   for that PR to close.
2. **Clean up** as AGENTS.md's Cleanup section says, but only what this task
   started, by its recorded handle (task ID, worktree, or a PID whose command
   line you checked), never by port or name pattern. Leave shared data,
   unpushed commits, and the user's uncommitted files alone and mention them.
   Unwatch any PR.
3. **Settle:** if every close and comment succeeded, settle the thread with
   `t3_thread_organize` in T3 Code as your last tool call, then post a short
   receipt. On any failure, report it and leave the thread unsettled.

## Continue

1. **Modernize** with `modernize`. With no PR yet, rebase a clean local branch
   onto the base and leave uncommitted edits alone.
2. **Summarize** in plain English the user can scan in 15 seconds, with no
   commit logs or diff play-by-play:
   - **What this is:** the problem and why it still matters, in one sentence.
   - **Where it's at:** the PR or issue link, what's built, the rebase or
     rework status, and live CI and review state.
   - **What's left:** one to three bullets of real blockers or remaining work.
   - **Next step:** one concrete action or decision, recommendation first.
