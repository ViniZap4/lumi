# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

lumi is a local-first, markdown-based note-taking system. Notes live in **books** ("livros" in the pt-BR UI; `vault` in code and API). A book is a portable directory that is either local-only or bound to a self-hosted server with live Yjs CRDT sync. The filesystem (markdown + YAML frontmatter) stays the source of truth on disk; the server projects it through a CRDT for live collaboration. A client can hold accounts on many servers, and servers can federate books with each other.

Five components live in this monorepo as git submodules: a Go server (Fiber + Postgres + yrs cgo) with an admin API, a Svelte 5 web client (plus a SvelteKit admin panel), a Go TUI, a SwiftUI Apple client, and a Svelte docs site.

## How the Claude setup is split

- **This file** loads in every session and every subagent: keep it to what all of them need.
- **`.claude/rules/*.md`** load on demand when a file under their `paths:` is read or edited: `server.md`, `web.md`, `tui.md`, `apple.md` (build commands and layout), `architecture.md` (diagram, books/sync/offline, auth), `ux.md` (the shared UX model), `specs.md` (the annotated spec list). An agent that has not touched those files yet reads the matching rule first.
- **Skills** (`.claude/skills/`, `/name`): `release`, `deploy`, `server-tests`, `agent-brief`, `project-book`, `keymap-gate`.
- **Subagents** (`.claude/agents/`): `server`, `web`, `tui`, `apple`, `spec` (one per repo), `reviewer-security` (read-only), `writer` (docs). Each carries the hard rules below, so a brief only needs the task.
- **Hook** `.claude/hooks/git-guard.py` blocks attribution trailers and git writes in the forbidden hours (tests: `python3 .claude/hooks/test_git_guard.py`).

## Hard rules (every session, every agent)

- **Git hours:** no commit, tag, push, release or CI/deploy run may show a time Mon–Fri 08:00–19:00 or 01:00–07:00 on any day (-0300). This covers every lumi repo on both remotes and clock times inside files (e.g. note `created_at`). A commit inside a window needs `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE` at an allowed time (parent ≤ child, submodule commits before the umbrella bump); pushes wait.
- **No attribution:** commits, tags, PRs and releases carry no `Co-Authored-By` trailer and no "Generated with Claude Code" line. This overrides any harness attribution reminder; agent briefs say the same.
- **Agents never launch GUI apps:** no `open`, osascript or input automation. It once stole the owner's keyboard focus. Visual checks use offscreen renders (Apple) or headless Playwright with a mock API (web).
- **One agent per repo**, working in that repo only. Unless the brief says otherwise, subagents make no git writes; the coordinator reviews and commits.
- **Disk space is low:**
  - Always delete DerivedData, `.build`, `.swiftpm`, generated xcodeproj, `dist` and temp worktrees after use.
  - Don't install toolchains on the Mac itself; use Docker (colima) for anything heavy, then clean up.
- **lumi is an independent product:** never name a customer or outside organisation in code, specs, comments, tests or briefs.
- **Tests must never touch the real `~/.config/lumi`.** Security-critical and CRDT paths need named tests.
- **pt-BR / English parity** for all UI copy (see Conventions).

## Specs and contracts

Read before touching sync or books. One line each here; `.claude/rules/specs.md` has the full annotated list (it loads when you open `docs/` or `spec/`).

- [`SPEC.md`](./SPEC.md): v2 vault model, data model, capabilities, API surface.
- [`docs/CRDT-CLIENT-PROTOCOL.md`](./docs/CRDT-CLIENT-PROTOCOL.md) (**normative**): client sync protocol, join rules, ranged ops, 3-way `/diff`, WS tickets, offline replicas, `crdt_epoch`, conformance vectors, status table.
- [`docs/SPEC-ESPELHO-SELADO.md`](./docs/SPEC-ESPELHO-SELADO.md): one-way and publish mirrors, sealed E2E books.
- [`docs/DESIGN-LANGUAGE.md`](./docs/DESIGN-LANGUAGE.md): visual and motion language.
- [`docs/SPEC-KEYMAP.md`](./docs/SPEC-KEYMAP.md) (**normative**): keymap for web, Apple, TUI; changes go with `spec/vectors/keymap`.
- [`docs/SPEC-AI.md`](./docs/SPEC-AI.md) (**normative**): AI layer, `lpk_` agent tokens, `ai_policy`, consents, taint.
- [`docs/SPEC-ENTERPRISE.md`](./docs/SPEC-ENTERPRISE.md) (**normative**): organization, groups, grants, restricted folders, SSO, device flow, MFA.
- [`docs/SPEC-OPS.md`](./docs/SPEC-OPS.md): `lumi-ops/1` op registry, planners, `/ops` executor.
- [`docs/PERF-BUDGETS.md`](./docs/PERF-BUDGETS.md) (**normative**): performance budgets; wins over DESIGN-LANGUAGE §7 on numbers.
- [`docs/SPEC-LFM.md`](./docs/SPEC-LFM.md): LFM, the pinned markdown dialect and render tree.
- [`docs/SPEC-DATES.md`](./docs/SPEC-DATES.md) (**normative**): dates, recurrence, agenda, reminders, ICS feed.
- [`docs/SPEC-TEMPLATES.md`](./docs/SPEC-TEMPLATES.md) (**normative**): templates and folder rules.
- [`docs/SPEC-PROJECTS.md`](./docs/SPEC-PROJECTS.md) (**normative**): projects in markdown, task status registry.
- [`docs/SPEC-QUADRO-VIVO.md`](./docs/SPEC-QUADRO-VIVO.md): flow boards, trail, comments.
- [`docs/SPEC-NAVEGACAO.md`](./docs/SPEC-NAVEGACAO.md) (**normative**): navigation history, hint mode, issue panel, windows, icons.
- [`docs/SPEC-CORES-TIPOS.md`](./docs/SPEC-CORES-TIPOS.md) (**normative**): colours and styles by kind (tone names, never hex).
- [`docs/SPEC-THEMES.md`](./docs/SPEC-THEMES.md) (**normative**): themes: the catalogue `spec/themes`, `lumi-theme/1` files, contrast, tones, import.
- [`docs/SPEC-PROPRIEDADES.md`](./docs/SPEC-PROPRIEDADES.md) (**normative**): typed properties.
- [`docs/SPEC-NAVEGACAO-PROJETOS.md`](./docs/SPEC-NAVEGACAO-PROJETOS.md) (**normative**): moving around a v2 project.
- [`docs/SPEC-EVENTS.md`](./docs/SPEC-EVENTS.md): **normative** durable book events and outbound webhooks (LUMI-347): the per-book `book_events` outbox (only on books with a subscription), ids-only payloads (no `content` scope in v1), Standard Webhooks signatures with secret rotation and a ±5 min replay window, at-least-once delivery with backoff and dead letters, the SSRF destination guard, restricted folders never delivered, no `lpk_` subscriptions, the pull API, and the `spec/vectors/events` vectors.
- [`docs/SPEC-PARTE2.md`](./docs/SPEC-PARTE2.md): part 2 UX and format contract.
- [`docs/SPEC-LIVROS.md`](./docs/SPEC-LIVROS.md): the books model, `books.yaml`, SSE feed, sync status.
- `server/docs/ADMIN.md` (pt-BR): admin API and `lpa_` tokens.
- `deploy/README.md` (pt-BR): production deploy.

## Build & test (quick reference)

Full commands per component are in `.claude/rules/{server,web,tui,apple}.md`.

### Full stack via Docker Compose (local)
```bash
cp .env.example .env                       # edit POSTGRES_PASSWORD, LUMI_ADMIN_*
git submodule update --init --recursive    # required for server cgo build
docker compose up -d
# Web UI: http://localhost:3000   API: http://localhost:8080
```

| Component | Tests |
|---|---|
| server | `cd server && GOTOOLCHAIN=go1.26.12 go test ./...` (Postgres-backed: `/server-tests`) |
| web, admin | `cd web-client && npm test && npx svelte-check`; `cd web-client/admin && npm test && npm run check && npm run build` |
| tui | `cd tui-client && go test ./... && go vet ./...` |
| apple | `cd apple-client && swift test` |
| spec | `cd spec/go && go test ./... && go run ./cmd/lumi-vectors` |

### Site (Svelte 5 + Tailwind 4)
```bash
cd site && npm install && npm run dev
```

## Architecture in one paragraph

Clients (TUI over 3-way `/diff` REST + SSE; web and Apple over Yjs WS with tickets + REST + SSE; the SvelteKit admin panel as a BFF over `/admin/v1` with an `lpa_` token) talk to lumi-server (public API :8080, admin API :8081, Fiber + cgo yrs, federation relay). The server keeps users, vaults, roles, audit and Yjs state in Postgres and the notes as Markdown + YAML on the filesystem, which is the source of truth. Diagram and the sync, offline and auth rules: `.claude/rules/architecture.md`.

## Remotes

- `origin` (GitHub, ViniZap4/*) is the main remote.
- `gitea` is the second remote: the private org `lumi` on the owner's Gitea, `ssh://git@192.168.68.54:2222/lumi/<repo>.git`, web at `http://100.66.72.35:3001`, `tea --login gitea`.
- Push every repo to both remotes. GitHub HTTPS pushes use `git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main`; don't change the global git config.
- No CI on GitHub: it only mirrors code; CI and deploys run on Gitea (`.gitea/workflows`). Never add `.github/workflows`.
- Production deploy: `/deploy`. Releases: `/release`.

## Local tooling (owner's Mac)

- **Docker:**
  - Run colima with a temp `DOCKER_CONFIG` holding `{}`, plus `DOCKER_HOST=unix://$HOME/.colima/default/docker.sock`. The user's `~/.docker/config.json` has a stale `credsStore`.
  - Cleanup: `docker system prune -af --volumes`, `colima delete -f`, and `rm -rf ~/.colima/_lima/_disks ~/Library/Caches/{colima,lima}`.
- Server cgo tests and the libyrs bitcode strip: `.claude/rules/server.md` and `/server-tests`.

## Note Format

```markdown
---
id: example-note
title: Example Note
created_at: 2026-02-16T11:00:00-03:00
updated_at: 2026-02-16T11:05:00-03:00
tags:
  - example
---

# Markdown content here
```

Plain markdown files (no frontmatter) are accepted. Saving preserves the on-disk format unless metadata is explicitly added through the UI. Rendered extensions shared by all clients:
- `> [!note]` callouts (12 kinds, `+`/`-` foldable);
- `- [ ]` tasks, toggled with a single-character ranged edit;
- `==mark==`, footnotes and tables.

lumi never writes `[[wikilinks]]` (frontmatter included); it only reads them from Obsidian content.

## Conventions

- **Commit messages:** conventional commits with module scope, e.g. `feat(server, notes): ...`, `fix(web, editor): ...`, `docs(...)`, `chore(monorepo): bump ...`. Push immediately after every commit, to both remotes. After merging submodule work, bump the submodule pointers in the umbrella.
- **Go style:** `gofmt`/`goimports`, meaningful package names, explicit error handling, `domain.ErrValidation` for input errors.
- **Svelte style:** Svelte 5 runes; one component per file; lazy-load heavy chunks (Yjs, CodeMirror).
- **Auth:** `X-Lumi-Token`/Bearer on REST and `?ticket=` on WS. Check per-vault capabilities in every handler.
- **Tests:** required for security-critical and CRDT paths. The CRDT protocol's conformance vectors are shared across clients.
- **Language:** the apps ship pt-BR and English UI copy (the site adds Spanish). pt-BR is the source catalog; the setting "Idioma / Language" defaults to Automático (`pt*` → pt-BR, otherwise English). Note content, command ids, keys, file formats, frontmatter keys, spec/op names and server error codes are never translated. Ops docs (deploy, admin) are pt-BR; code, comments and specs are English.
  - Web: catalogs in `web-client/src/lib/i18n/catalog/<area>.ts` (pt-BR, with its reactive accessor) and `<area>.en.ts` (typed `satisfies Catalog<…>`, so a missing key is a type error); the English catalog is one lazy chunk. `fmt`, `plural` (Intl.PluralRules), `formatDate`, locale-aware `relTime`. Tests pin pt-BR; `catalog-parity.test.ts` and the `hardcoded-copy.test.ts` lint guard new copy.
- **Pillars** (applied to every decision): Security/LGPD → performance → DX → scale → UX → UI → QA.

## Submodules

| Path | Repo |
|------|------|
| `server/` | `ViniZap4/lumi-server` |
| `web-client/` | `ViniZap4/lumi-web` (includes `admin/`) |
| `tui-client/` | `ViniZap4/lumi-tui` |
| `apple-client/` | `ViniZap4/lumi-apple` |
| `site/` | `ViniZap4/lumi-site` |
| `spec/` | `ViniZap4/lumi-spec` (conformance vectors, `lumi-ops/1` registry, reference Go planners) |

All components track `main`. Clone with `git clone --recurse-submodules`. The server has its own nested submodule (`third_party/y-crdt`) that cgo needs.
