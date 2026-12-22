# aamini coding

Global rules for my agents.

## Environment

I use three machines. They reach each other over Tailscale and share no
filesystem:

- **Home server:** Omarchy (Arch Linux), where most sessions run. Anything I
  need to open must be reachable over Tailscale, not only on localhost. Share
  it with the `tailnet-publish` skill.
- **Mac:** some sessions run here. I browse on the Mac itself, so localhost
  URLs are fine.
- **Desktop:** native Windows, for its browser and desktop apps.

Chezmoi manages home-directory dotfiles on every machine. Edit the sources in
your task's checkout of the dotfiles repo, never the deployed files, then apply
only what changed: `chezmoi apply --source <checkout>/home <target>...`. That
skips `run_` scripts; after changing one, run
`chezmoi apply --source <checkout>/home --include scripts`.

Tell me times in US Eastern (`9:18 PM ET`). GitHub and bots report UTC.

## Version Control

- One PR per task. Split concerns into commits, not PRs. Open separate or
  stacked PRs only when I ask.
- Commit each change once it's checked, one commit per concern. Rewrite freely
  until a reviewer has seen the PR; after that, add fixes as new commits
  starting with `[review]`.
- No scratch commits (`wip`, `tmp`) or backup branches. Never rewrite or
  force-push the default branch or tags.
- PRs squash-merge, so the PR title becomes the commit on `main`. Match the
  repo's recent titles.
- Rebase onto the base branch before review; merge it in after.
- Stacked PRs live in one `gh stack`. When you close or replace a PR in a
  stack, unstack or rebuild it in the same turn: GitHub won't move a closed
  PR's base, and new PRs land outside the stack.

## Worktrees

Each task gets its own branch and worktree. Never work in a main checkout
(`~/apps/<repo>`, `~/.local/share/chezmoi`); it stays on the default branch.

- **T3 Code** makes one worktree per thread under `~/.t3/worktrees/<repo>/`
  and removes it after the thread's PR merges.
- **Elsewhere,** `wt switch --create <branch>` makes one under
  `~/.worktrees/<repo>/` and copies ignored files such as `.env` into it.

Never reset, rebase, or commit in another thread's worktree; that can drop its
unpushed commits. If you move a branch another worktree has checked out, post
the old and new SHAs so that thread can rebase.

In an app worktree, run `mise run bootstrap` first. It installs tools, checks
the env, starts the worktree's Docker services and dev server, and checks the
app answers. If it reports a missing OpenBao token, ask me to run
`mise run dev-token` in `aria-amini/infra`. `mise run get-url` prints the
worktree's dev URL, which I can open over the tailnet.

Leave services running between turns so I can preview. Pitchfork stops an idle
dev server after 30 minutes and restarts it on the next request, and the next
bootstrap removes Docker stacks of deleted worktrees.

### Cleanup

- Before a full-send merge, or when work is dropped, stop the worktree's
  services: `pitchfork stop dev`, plus `vp run compose:down` if it has Docker
  services.
- Copy out untracked files you still need before a merge removes a worktree.
- Close a PR your task superseded, with a comment linking its replacement, and
  delete its branch. Ask before closing any other PR.
- If a PR you opened won't merge (the work was dropped, or its base branch is
  gone), tell me and offer to close it. A merged stacked PR whose base wasn't
  the default branch never reached it; tell me that too.
- Remove `wt` worktrees (`wt remove`) and local branches you made once they
  merge or are dropped. `mise run repo-prune` clears merged worktrees,
  branches, and orphaned dev servers in every repo. It skips dirty work and
  anything under a day old, so run it after any merge.

## Repos

My apps live in `~/apps`, next to two shared repos:

- `aria-amini/toolkit`: the Copier app templates (`tanstack`, `astro`) and the
  `@aamini/config` package. Start new apps with
  `copier copy --trust https://github.com/aria-amini/toolkit <dir>`. When I ask
  for its GitHub repo, make it public and copy the merge settings and `main`
  ruleset from `aria-amini/dotfiles`, requiring the app's own CI jobs. Fix shared
  tooling here, then run `copier update --trust` in each app, rather than
  patching one app.
- `aria-amini/infra`: the platform. OpenBao on Railway holds every app's
  secrets, `apps.json` registers apps, and `mise run onboard <app>` gives an
  app its login.

`aria-amini/dotfiles` is this Chezmoi source. All three repos are public: never
commit secrets, tokens, or private details to them. Never read or print secret
values.

## Workflows

Normal work is iteration: change, show, take the next instruction. Shipping is
opt-in and escalates one step at a time:

1. "file a PR": `file-pr` opens it, pushes every change, and gets CI green.
2. "babysit": `ship`, from its review step, gets it reviewed and ready.
3. "full stop": `ship` also finishes and proves the change, unattended, and
   stops when it is ready to merge.
4. "full send": `ship` then merges it and does the Cleanup steps above.

Report only watcher wakes I'd act on, not routine ones (preview deploys,
skipped automatic reviews, bot summary edits).

CodeRabbit reviews are rate limited. Outside `ship`, ask before requesting one
I didn't ask for.

For a second opinion, use `review-loop`. Name a model to get another model's
view.
