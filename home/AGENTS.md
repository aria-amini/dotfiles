# Aria Coding (Global Rules)

## About me

- I'm a solo developer and my name is Aria Amini.
- I am a professional SWE of 8 yoe and have B.S. in Computer Science.
- My github is https://github.com/aria-amini.

## Environment

- I prefer remote development. I have a 24/7 Omarchy Home Server that can be SSH'ed into with `ssh home-server` and is the main device I do coding tasks on. For my personal devices, I have a Desktop PC, a MacBook Pro, and my iPhone which I typically use to connect as clients with T3 code. To share documents with me, use the `tailnet-publish` skill otherwise I can't access localhost links.
- I manage my config across machines using a [dotfiles repo](https://github.com/aria-amini/dotfiles). Edit the source in your worktree, never the deployed file, then run `chezmoi apply --source <worktree>/home <deployed file>`.

## Other Repos

The dotfiles repo is my Home Repo: start work that spans repos there, and keep
shared skills and rules there. Before working in a repo below, read its
`AGENTS.md`, or its README if it has none.

- cocochef (recipe app, web and iPhone): `~/apps/cocochef`. Clone from https://github.com/aria-amini/cocochef if missing.
- imdbgraph (TV episode ratings graphs): `~/apps/imdbgraph`. Clone from https://github.com/aria-amini/imdbgraph if missing.
- portfolio (my portfolio site): `~/apps/portfolio`. Clone from https://github.com/aria-amini/portfolio if missing.
- pc-tune-ups (static site for PC Tune-Ups): `~/apps/pc-tune-ups`. Clone from https://github.com/aria-amini/pc-tune-ups if missing.
- toolkit (app templates and the `@aamini/config` package my apps share): `~/apps/toolkit`. Clone from https://github.com/aria-amini/toolkit if missing. Fix shared app config and template text here, not in each app.
- infra (OpenBao on Railway, which holds every app's secrets): `~/apps/infra`. Clone from https://github.com/aria-amini/infra if missing.
- minecraft (modded Minecraft server): `~/apps/minecraft`. Clone from https://github.com/aria-amini/minecraft-server if missing.
- career-ops (third-party tool, not mine): `~/apps/career-ops`. Clone from https://github.com/career-ops-hq/career-ops if missing. Don't push to it; my data goes in career-data.
- career-data (my private data for career-ops): `~/apps/career-data`. Clone from https://github.com/aria-amini/career-data if missing. Never copy its contents into another repo.

## Personal files

My private documents live in OpenCloud. On the Mac they sync to `~/OpenCloud/Personal`. Other machines have no local copy unless that folder exists there; don't read or change OpenCloud's storage on the server.

- Look there only when my task needs personal info. Start with `USER.md`, then open only the files the task needs.
- Ask before opening ID, health or financial documents, unless I named them.
- Treat it as read-only unless I ask for a change. Edits and deletes sync to the server and my other devices.
- Never copy its contents into repos, commits, PRs, logs, memory, or outside services without my OK.

## Rules/Workflow

- Give times in US Eastern.
- Work in your task's own worktree, and never change another thread's. `~/apps/<repo>` and `~/.local/share/chezmoi` stay on `main`.
- Most of my repos are public. Never commit secrets or private details, and never print secret values.
- Keep each PR to one concern, ideally under about 500 changed lines, so reviewers miss less and it can merge on its own. The exception is a repo where every PR still needs CodeRabbit: group small changes there, because its reviews are limited.
- Before filing a PR, I like to clean up the commit history into one commit per concern. Don't rewrite commits after code review because I don't want to mess up with incremental review systems. After code-review, push `[review]` commits for follow up fixes and try not to force push after.
- Follow my workflow skills: `file-pr`, `review-loop`, and `ship`. When I say "babysit", "full stop", or "full send", I mean `ship`.
