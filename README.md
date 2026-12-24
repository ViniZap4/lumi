# lumi

A local-first, markdown-based note-taking system, free software and self-hosted. Notes live in **books** (`vault` in code and API): portable directories of markdown + YAML frontmatter that are either fully local or bound to a self-hosted server with live Yjs CRDT sync. The filesystem stays the source of truth on disk; the server projects it through a CRDT for real-time collaboration. A client can hold accounts on many servers, and servers can federate books with each other.

> Full spec: [`SPEC.md`](./SPEC.md) · Docs site: [lumi-note.vercel.app/docs](https://lumi-note.vercel.app/docs)

## Features

- **Books and sync.** Local-only or server-bound books, live multi-user editing (web, Apple), offline replicas that merge on reconnect, REST 3-way sync for the TUI, one-way mirrors and public publish mirrors, federation between servers.
- **Keyboard-first clients.** The same keymap on web, Mac app and TUI: floating explorer, vim editing, splits, hint mode, command palette, Reading / Live / Source views.
- **Notes and views.** CommonMark + GFM + Obsidian conventions (callouts, tasks, tables, embeds, transclusion), Kanban boards, JSON Canvas, table views, attachments.
- **Typed properties.** Frontmatter keys get types (date, select, person, note, status, ...) with typed editors and suggestions.
- **Templates and dates.** `Modelos/` templates with Obsidian-compatible placeholders; one date reader for tasks, recurrence, reminders, agenda/calendar views and an ICS feed.
- **Projects in markdown.** Projects, backlog, sprints, milestones, issues and roadmap, with six views (Quadro, Backlog, Sprint, Roadmap, Issues, Relatorios), a project panel that works as a window, and a configurable task status registry.
- **AI layer (optional).** Scoped `lpk_` agent tokens, per-book `ai_policy`, a consent ledger, and human confirmation of destructive or tainted agent writes.
- **Enterprise layer (optional).** One organization per server, nested groups, grants and effective roles, personal/group/org books, restricted folders enforced on every surface, OIDC and GitHub SSO, TOTP MFA, a device flow for the TUI, and an admin API and panel. A server with no organization behaves as without it.
- **Security and LGPD.** Hashed sessions, account lock-out, audit log with retention, replicas wiped on sign-out.

Contracts and specs (all in [`docs/`](./docs)): [`CRDT-CLIENT-PROTOCOL`](./docs/CRDT-CLIENT-PROTOCOL.md), [`SPEC-LIVROS`](./docs/SPEC-LIVROS.md), [`SPEC-ENTERPRISE`](./docs/SPEC-ENTERPRISE.md), [`SPEC-AI`](./docs/SPEC-AI.md), [`SPEC-OPS`](./docs/SPEC-OPS.md), [`SPEC-PROJECTS`](./docs/SPEC-PROJECTS.md), [`SPEC-PROPRIEDADES`](./docs/SPEC-PROPRIEDADES.md), [`SPEC-TEMPLATES`](./docs/SPEC-TEMPLATES.md), [`SPEC-DATES`](./docs/SPEC-DATES.md), [`SPEC-LFM`](./docs/SPEC-LFM.md), [`SPEC-KEYMAP`](./docs/SPEC-KEYMAP.md), [`SPEC-ESPELHO-SELADO`](./docs/SPEC-ESPELHO-SELADO.md), [`PERF-BUDGETS`](./docs/PERF-BUDGETS.md). Building a second client or an integration: start at [`docs/INTEGRATION.md`](./docs/INTEGRATION.md).

## Download

**Latest release: [v0.4.12](https://github.com/ViniZap4/lumi/releases/tag/v0.4.12)** · [all releases](https://github.com/ViniZap4/lumi/releases)

**Test version of 0.5.0: [v0.5.0-rc4](https://github.com/ViniZap4/lumi/releases/tag/v0.5.0-rc4)** (pre-release, with its known limits in the notes). The table below is the stable version.

| Platform | File |
|----------|------|
| macOS app (Apple Silicon + Intel, macOS 26+) | [`Lumi_v0.4.12_macos_universal.dmg`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/Lumi_v0.4.12_macos_universal.dmg) |
| TUI — macOS Apple Silicon | [`lumi-tui_v0.4.12_darwin_arm64.tar.gz`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/lumi-tui_v0.4.12_darwin_arm64.tar.gz) |
| TUI — macOS Intel | [`lumi-tui_v0.4.12_darwin_amd64.tar.gz`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/lumi-tui_v0.4.12_darwin_amd64.tar.gz) |
| TUI — Linux x86_64 | [`lumi-tui_v0.4.12_linux_amd64.tar.gz`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/lumi-tui_v0.4.12_linux_amd64.tar.gz) |
| TUI — Linux ARM64 | [`lumi-tui_v0.4.12_linux_arm64.tar.gz`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/lumi-tui_v0.4.12_linux_arm64.tar.gz) |
| TUI — Windows x86_64 | [`lumi-tui_v0.4.12_windows_amd64.zip`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/lumi-tui_v0.4.12_windows_amd64.zip) |

Checksums: [`SHA256SUMS.txt`](https://github.com/ViniZap4/lumi/releases/download/v0.4.12/SHA256SUMS.txt).

The macOS app is ad-hoc signed and **not notarized**: on first launch right-click → Open, or run `xattr -dr com.apple.quarantine /Applications/Lumi.app`. For the TUI, put `lumi` on your `PATH`, then `lumi login https://your-server` and `lumi`.

## Architecture

```
┌─────────────────┐  ┌──────────────┐  ┌──────────────────┐
│   TUI Client    │  │  Web Client  │  │   Apple Client   │
│ (Go + Bubbletea)│  │  (Svelte 5)  │  │    (SwiftUI)     │
└────────┬────────┘  └──────┬───────┘  └────────┬─────────┘
         │                  │                   │
  snapshot+diff       Yjs WS + REST       Yjs WS + REST
  REST sync           (live awareness)    (yswift + presence)
         │                  │                   │
         └──────────────────┼───────────────────┘
                            │
                  ┌─────────▼──────────┐
                  │  lumi-server (v2)  │
                  │  Fiber + cgo yrs   │
                  └─────────┬──────────┘
                            │
              ┌─────────────┴────────────┐
              │                          │
       ┌──────▼──────┐         ┌─────────▼─────────┐
       │  Postgres   │         │   Filesystem      │
       │ users/vaults│         │  <vault>/notes/   │
       │ roles/audit │         │  Markdown + YAML  │
       │ Yjs state   │         │ (source of truth) │
       └─────────────┘         └───────────────────┘
```

- **Vault = unit of work.** Portable directory containing notes + a `.lumi/` metadata folder. Local-only or bound to a server. Sync is opt-in per vault.
- **Multi-tenant server.** Fiber + Postgres host many vaults with per-vault custom roles, invite-link signup, session auth. The admin API (`/admin/v1`, `lpa_` tokens) runs on a separate listener, with a SvelteKit panel in `web-client/admin`.
- **Yjs CRDT** drives live collaboration. Web and Apple clients exchange Yjs updates + awareness/presence over WebSocket (single-use `?ticket=`). The TUI uses REST with a 3-way `/diff` (no live cursors, `$EDITOR` is opaque).
- **FS-CRDT bridge.** External markdown edits are detected via fsnotify and diff-merged into the CRDT, then broadcast to all subscribers.

## Repository

Each component is a separate repo, linked here as a git submodule:

| Component | Path | Repo | Stack |
|-----------|------|------|-------|
| Server | `server/` | [ViniZap4/lumi-server](https://github.com/ViniZap4/lumi-server) | Go 1.26, Fiber v2, pgx/v5, yrs (cgo) |
| Web client | `web-client/` | [ViniZap4/lumi-web](https://github.com/ViniZap4/lumi-web) | Svelte 5, Vite 7, CodeMirror 6, Yjs |
| TUI client | `tui-client/` | [ViniZap4/lumi-tui](https://github.com/ViniZap4/lumi-tui) | Go 1.26, Bubbletea |
| Apple client | `apple-client/` | [ViniZap4/lumi-apple](https://github.com/ViniZap4/lumi-apple) | SwiftUI, yswift (iOS / iPadOS / macOS / visionOS) |
| Spec | `spec/` | [ViniZap4/lumi-spec](https://github.com/ViniZap4/lumi-spec) | Conformance vectors, `lumi-ops/1` registry, Go planners |
| Site | `site/` | [ViniZap4/lumi-site](https://github.com/ViniZap4/lumi-site) | Svelte 5, Tailwind 4 |

### Clone

```bash
git clone --recurse-submodules git@github.com:ViniZap4/lumi.git
```

If already cloned without submodules:

```bash
git submodule update --init --recursive
```

The server depends on `third_party/y-crdt` (a submodule of `lumi-server`); the recursive flag is required.

## Prerequisites

| Dependency | Required by | Install |
|------------|-------------|---------|
| Docker + Compose | Full-stack deployment | [docker.com](https://www.docker.com/) |
| Go 1.26 (toolchain `go1.26.12`) | Server (standalone) | [go.dev/dl](https://go.dev/dl/) |
| Rust (stable) | Server (cgo yrs build) | [rustup.rs](https://rustup.rs/) |
| Postgres 16 | Server (standalone) | bundled in compose |
| Go 1.26 | TUI client | [go.dev/dl](https://go.dev/dl/) |
| Node 20+ / npm | Web client, Site | [nodejs.org](https://nodejs.org/) |
| Xcode 26+, Swift 6.2 | Apple client | macOS only |

Optional TUI media: `timg`, `chafa`, `viu` for images; `ffmpeg` for video thumbnails.

## Quick Start

### Docker Compose (recommended)

```bash
cp .env.example .env                       # edit POSTGRES_PASSWORD, LUMI_ADMIN_*
git submodule update --init --recursive
docker compose up -d

# Web UI: http://localhost:3000
# API:    http://localhost:8080
```

On first boot, if `LUMI_ADMIN_USERNAME` + `LUMI_ADMIN_PASSWORD` are set and the users table is empty, the server seeds a single admin account. Otherwise, sign up via an invite link.

> `VITE_LUMI_SERVER_URL` is baked at image build time. After changing `LUMI_SERVER_URL`, rebuild: `docker compose build web`.

### Server (standalone)

```bash
cd server
git submodule update --init --recursive    # pulls third_party/y-crdt
make libyrs                                 # builds libyrs.a via cargo
docker compose up -d postgres               # local Postgres on :5432
make migrate                                # apply migrations
make run                                    # http://localhost:8080
```

### Web client (standalone)

```bash
cd web-client
npm install
npm run dev                                 # http://localhost:5173
```

### TUI client

```bash
cd tui-client
go build -o lumi
./lumi                                      # vault picker if vaults registered
./lumi ../vaults/personal                   # open a local vault
./lumi login https://lumi.example.com       # sign in to a server
./lumi vault clone https://lumi.example.com/personal
./lumi vault manage                         # interactive vault TUI
```

### Apple client

```bash
cd apple-client
make bootstrap
make open                                   # opens Xcode
```

## Environment Variables

### Server (`docker compose` / `lumi-server`)

| Variable | Default | Description |
|----------|---------|-------------|
| `LUMI_DATABASE_URL` | — (required) | Postgres connection string |
| `LUMI_ROOT` | — (required) | Vault root directory |
| `LUMI_PORT` | `8080` | HTTP listen port |
| `LUMI_BIND_ADDR` | `0.0.0.0` | Listen address |
| `LUMI_REQUIRE_TLS` | `true` | Refuse non-loopback bind without upstream TLS |
| `LUMI_ALLOWED_ORIGINS` | — | CSV of allowed CORS origins |
| `LUMI_REGISTRATION` | `invite-only` | `invite-only` or `open` |
| `LUMI_AUTO_MIGRATE` | `false` | Apply pending migrations at startup |
| `LUMI_ADMIN_USERNAME` | — | First-boot admin bootstrap (with password) |
| `LUMI_ADMIN_PASSWORD` | — | First-boot admin bootstrap (with username) |
| `LUMI_PUBLIC_BASE_URL` | — | Public URL for invite links |
| `LUMI_AUDIT_RETENTION_DAYS` | `90` | LGPD audit retention |
| `LUMI_TOS_VERSION` | — | Records consent at signup if set with privacy version |
| `LUMI_PRIVACY_VERSION` | — | Records consent at signup if set with ToS version |
| `LUMI_LOG_FORMAT` | `json` | `json` or `console` |
| `LUMI_LOG_LEVEL` | `info` | `debug` / `info` / `warn` / `error` |

### Web client

| Variable | Default | Description |
|----------|---------|-------------|
| `VITE_LUMI_SERVER_URL` | `http://localhost:8080` | API server URL (build-time only) |

### Compose

| Variable | Default | Description |
|----------|---------|-------------|
| `POSTGRES_USER` / `POSTGRES_PASSWORD` / `POSTGRES_DB` | `lumi` / `lumi` / `lumi` | Bundled Postgres credentials |
| `LUMI_PORT` | `8080` | Host port for the API |
| `WEB_PORT` | `3000` | Host port for the web UI |
| `VAULTS_PATH` | `./vaults` | Host path mounted at `/vaults` |
| `LUMI_SERVER_URL` | `http://localhost:8080` | URL baked into the web bundle |

See `.env.example` for the complete list. Opt-in server settings (publish mirrors, metrics, enterprise) are described in [`server/docs`](./server/docs) and [`docs/SPEC-ENTERPRISE.md`](./docs/SPEC-ENTERPRISE.md).

### Production

Self-hosting in production (Compose behind Tailscale, CI gate, backups, rollback, admin panel) is covered in [`deploy/README.md`](./deploy/README.md) (pt-BR). For a server that hosts an organization (SSO, MFA, groups, restricted folders), see its section "Servidor de uma organização".

## Note Format

```markdown
---
id: my-note-id
title: My Note Title
created_at: 2026-02-16T10:00:00Z
updated_at: 2026-02-16T10:00:00Z
tags:
  - example
---

# My Note Title

Markdown body, with [regular links](other-note.md). lumi reads Obsidian `[[wikilinks]]` but never writes them.
```

Plain markdown files (no frontmatter) are accepted — lumi preserves the on-disk format on save unless metadata is explicitly added through the UI.

## API

REST + WebSocket served by `lumi-server`. Full surface and protocol live in [`SPEC.md`](./SPEC.md) (API surface section).

Auth is session-based: `POST /api/auth/login` returns a session token; subsequent calls send `X-Lumi-Token` or Bearer (REST) and a single-use `?ticket=` (WS). Per-vault custom roles gate every mutation; the seed roles are Admin / Editor / Viewer / Commenter.

## Pillars

Applied to every design decision, in order: Security/LGPD → performance → DX → scale → UX → UI → QA. LGPD compliance is a hard constraint.

## License

lumi is free software, made for the community, under the [GNU Affero General Public License v3.0](./LICENSE) (`AGPL-3.0-only`).
You can use, study, change and share it at no cost, as long as you keep the credit and the license.
Anyone who distributes a modified lumi, or offers it to others as a network service, must publish the complete source of that version under the same license.

Copyright (C) 2026 ViniZap4 and the lumi contributors.

## Credits

Built with [Fiber](https://gofiber.io), [Bubbletea](https://github.com/charmbracelet/bubbletea), [Svelte](https://svelte.dev), [CodeMirror](https://codemirror.net), [Yjs](https://yjs.dev) / [y-crdt](https://github.com/y-crdt/y-crdt), and [Go](https://golang.org).

Running lumi for an organization (secrets, SSO, MFA, audit, backups, go-live checklist; pt-BR): [`deploy/ORGANIZACAO.md`](./deploy/ORGANIZACAO.md).
