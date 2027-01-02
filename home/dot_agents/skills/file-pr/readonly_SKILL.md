---
name: file-pr
description: Open a PR and get its CI green. Use when the user asks to file, open, or create a PR, or to get one's checks passing.
---

# File PR

The PR is open, every change is pushed, and CI, or the local command that takes
its place, has passed. Review and merging
belong to the `ship` skill.

## Open it

Check whether a PR for this branch already exists. If none does, rebase onto the
base branch. Check that the diff against it matches the goal. Unless the
description already has its line, run `review-loop` on the whole change and put
the line it gives you there.

Stacked PRs live in one `gh stack`. When you close or replace one, unstack or
rebuild it in the same turn: GitHub won't move a closed PR's base.

The title becomes the squash commit, so follow the repo's recent titles and say
why the change matters:

> ❌ perf(server): negotiate permessage-deflate on the websocket
>
> ✅ perf(server): cut websocket frame size by 70%+ with gzipping

Open the description with the problem, in the terms of the user's request, then
briefly explain the solution. Don't inventory the changes. Add a short
`## Verification` section on how you proved the change and which tests you
kept (`Tests kept: none` is fine when the proof was throwaway). List work the
merge leaves behind (`chezmoi apply` targets, `copier update` in apps, a
platform workflow run) under a `## Cleanup` heading near the end.

Check the title, description, and attachments for secrets and private details.
Open a real PR, not a draft, so review bots run.

## Get CI green

Where the repo's `AGENTS.md`, as it stands on the default branch, has a local
command take CI's place for a PR to this base, run that before opening the PR and
after each change. You're done when it passes on the latest push, and Verification
says on which commit: don't wait for CI on that PR.

On any other PR, fix real CI failures, and tell them apart from infrastructure flakes. Stop when
the required checks pass on the latest push.

Never write your own polling loop. Every watcher on a GitHub account shares one
rate limit, so use one per PR:

- **T3 Code:** `watch_pull_request`. "Stopped watching, could not read it"
  usually means the GraphQL limit is used up: check
  `gh api rate_limit --jq .resources.graphql`, wait for `reset` with one
  background command, then watch again.
- **Elsewhere:** `gh pr checks <pr> --watch --fail-fast`, started again after
  each push. It covers CI only.

REST still works when GraphQL is used up: `repos/<owner>/<repo>/pulls` to open
or read a PR, and `commits/<sha>/check-runs` plus `commits/<sha>/statuses` for
its checks (`gh api --paginate`). Statuses keep their history, so judge each
context by its newest entry.
