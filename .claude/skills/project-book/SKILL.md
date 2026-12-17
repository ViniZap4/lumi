---
name: project-book
description: Track lumi work in the official project book "lumi (projeto)" with the TUI CLI (lumi issue list/create/set/move) - capture syntax, statuses, projects, and the rule to write through the server, never the local folder. Use when creating, updating or querying LUMI issues or syncing docs/BACKLOG.md.
argument-hint: "[what to record or look up]"
---

# Project book: $ARGUMENTS

`lumi (projeto)` is the official project management **and** documentation book of lumi (dogfooding). It uses projects model 2 (`docs/SPEC-PROJECTS-V2.md`, prefix `LUMI`) and is bound to the owner's server (`lumi-api`). `docs/BACKLOG.md` (pt-BR) is secondary and kept in step.

## Rules

- **Write through the server only:** the `lumi` CLI (or `POST /api/vaults/<id>/ops`). Never edit files in `~/lumi/lumi-projeto/` directly: the local folder does not sync both ways (LUMI-254).
- Run commands from `~/lumi/lumi-projeto` with the book name quoted: `B="lumi (projeto)"`.
- Track every new request or bug here first. Bugs found while using the book go first in the queue.
- Quiet notes: short titles, no essay bodies. lumi never writes `[[wikilinks]]`.
- Demo content for features goes to the **Exemplos** book (also bound, through CLI/ops), never to throwaway books.
- Help: `LUMI_LANG=en lumi issue --help` (and `lumi cycle --help`). The CLI binary is `~/.local/bin/lumi`.

## Read

```sh
cd ~/lumi/lumi-projeto; B="lumi (projeto)"
lumi issue list "$B" 'status:open' --limit 300            # filters seen in use: status:open, status:all, type:epic, parent:LUMI-11, p1
lumi issue list "$B" --json                                # full data for scripts
lumi issue tree "$B" 'parent:LUMI-11'
lumi project status "$B/lumi-server"
lumi roadmap "$B"
```

## Create (capture line)

`!type` (feature, bug, task, epic, chore), `p1|p2|p3`, `+project` (one or more of `lumi-server`, `lumi-web`, `lumi-admin`, `lumi-tui`, `lumi-apple`, `lumi-spec`, `lumi-site`), `@person`, `#label`, `>KEY` (parent), `~5` (estimate), then the title (pt-BR):
```sh
lumi issue create "$B" '!bug p2 +lumi-apple +lumi-spec Quadro: o foco não rola até o card fora da tela' | tail -1
lumi issue create "$B" '!feature p1 +lumi-server +lumi-web Título curto' --parent LUMI-11
```
The command prints the new key; grab it with `lumi issue list "$B" 'type:epic' | grep '<title>' | awk '{print $1}'` when you need it for children.

## Update

```sh
lumi issue set "$B/LUMI-342" status doing      # todo | doing | review | done
lumi issue set "$B/LUMI-142" type epic
lumi issue set "$B/LUMI-342" projects +lumi-tui   # +v / -v add or remove; none clears
lumi issue move "$B/LUMI-342" done --before LUMI-300
```
Add `--json` and check `.ok` when scripting many updates.

## When a wave ships

1. Set the issues to `review` (owner tests near the end) or `done` when the owner confirmed.
2. Update the matching "Andamento" line in `docs/BACKLOG.md`.
3. After a spec or brief change, mirror the docs: `scripts/mirror-docs-to-book.sh` (copies `SPEC.md`, `docs/*.md` and `docs/briefs/*.md` into `Documentação/Specs` and `Documentação/Briefs`). It writes into the local folder: check LUMI-254's status before relying on it reaching the server.
4. Commit only `docs/BACKLOG.md` (the coordinator does it, in the allowed hours).
