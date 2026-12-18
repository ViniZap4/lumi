---
paths:
  - "server/**"
---

# Server (`server/`, Go 1.26, cgo yrs)

Submodule `ViniZap4/lumi-server`. Running the tests against Postgres in colima: the `server-tests` skill.

## Build & run
```bash
cd server
make libyrs                                 # cargo build yffi static lib (bitcode stripped) → internal/crdt/{lib,include} (gitignored)
docker compose up -d postgres
make migrate && make run                    # http://localhost:8080
GOTOOLCHAIN=go1.26.12 go test ./...         # matches CI; see "Local tooling" for the libyrs bitcode strip
make test-integration                       # testcontainers (two-server federation suite), needs Docker
go run ./cmd/lumi-server migrate up|down N|status
go run ./cmd/lumi-server token create <name> [--ttl 90d]   # admin lpa_ token (CLI only)
go run ./cmd/lumi-server token revoke <id>
go run ./cmd/lumi-server mirror list|status|resync|pause|resume <id>   # one-way mirrors (docs/SPEC-ESPELHO-SELADO.md)
go run ./cmd/lumi-server mirror promote <vault> --confirm               # CLI only
go run ./cmd/lumi-server publish enable <vault> --slug s [--robots noindex|index] | disable <vault> | list [--json]   # publish mirror, CLI only (needs LUMI_PUBLISH_ENABLED=true)
go run ./cmd/lumi-server admin grant|revoke|list <user>   # server_admin flag: panel username+password login (lps_ sessions, 12 h)
```

## Layout
- `cmd/lumi-server/`: entrypoint, env config, Fiber wiring, `migrate` and `token` subcommands.
- `internal/auth`, `users`, `vaults`, `roles`, `members`, `invites`, `notes`, `audit`, `capguard`: domain services and handlers.
- `internal/crdt`: yrs cgo wrapper, doc registry, snapshot/update persistence, `crdt_epoch` stamping.
- `internal/wsync`: Yjs WebSocket hub, tickets, awareness, debounced FS mirror.
- `internal/feed`: SSE feed and `/changes`.
- `internal/federation`: server↔server relay.
  - Manifests and announces carry the epoch, and frontmatter travels in `noteMeta2`.
  - Home enforces a per-link capability ceiling on everything a follower sends.
  - One-way mirrors: the mirror is read-only and home only sends. Reconnects resume from `home_seq`, divergent notes are rebuilt, and a daily integrity pass rewrites drifted files.
  - Publish mirrors: home filters every frame by the owner's scope; the notes are served anonymously from the mirror.
- `internal/notes/ops_*.go`, `internal/specops`: the `lumi-ops/1` executor (`POST /api/vaults/:vault/ops`, changesets + `POST /api/changesets/:id/revert`, `/outline`, `/structure`; `server/docs/OPS.md`) over planners vendored from `spec/` by `scripts/sync-spec.sh`.
- `internal/publish`: anonymous `GET /api/public/books/:slug[/notes/:id]` for publish mirrors (rate-limited, cookie-less).
- `internal/metrics`: opt-in Prometheus `/metrics`.
- `internal/fswatch`: fsnotify, diff-merges external edits into the CRDT.
- `internal/admin`: admin API.
- `internal/favicons`: authenticated `GET /api/favicons/:host` proxy (SSRF-guarded, disk cache) so clients never contact third-party sites.
- `internal/calendar`: `lpc_` calendar tokens and the public ICS feed `GET /api/calendars/<token>.ics` (docs/SPEC-DATES.md); the agenda index lives in `internal/notes`.
- `internal/agent`: `lpk_` agent tokens, route allowlist, `ai_policy`, consents, runs/taint and confirmations (`server/docs/AI.md`).
- `internal/storage/{fs,pg}` and `internal/domain`.
- `internal/access`, `orgs`, `groups`, `folders`: the enterprise layer (docs/SPEC-ENTERPRISE.md, E1): one optional organization, nested groups, grants and the effective-access resolver (LISTEN/NOTIFY cache); `lumi-server org create|show` (CLI only). `internal/sso`, `deviceflow`, `mfa`, `secretbox`, `retention`: SSO, the TUI device flow, TOTP/recovery and step-up, the secret keyring, the opt-in audit prune (E2–E7).
- `migrations/`: up to `0028_enterprise_federation` (0027 token exchange, 0028 enterprise federation: trust keys, held folders, parked deltas, sever hides; 0021 SSO, 0022 MFA, 0023 audit retention, 0024 session root auth, 0025 SSO with a lumi factor, 0026 folder rules and ACL, tombstone `reason`/`old_path`/`new_id`; 0020 organization, groups, grants, `invited_by`, targeted invites; 0018 issue index, 0019 Quadro vivo: flow steps, trail, comments index; 0009 admin login, 0010 mirror + tombstone epochs, 0011 device links for the shared Mac app/TUI login, 0012 `publish_settings`, 0013 `changesets`, `op_requests`, `sessions.client`, `note_yjs_updates.changeset_id`, 0014 `agent_tokens`/`agent_runs`/`ai_confirmations`, 0015 `vaults.ai_policy` + `ai_consents`, 0016 `vault_files` attachments change log, 0017 `vaults.book_settings` + `calendar_tokens`). Numbering is by merge order with no gaps or reserved ranges (`scripts/check-migrations.sh` in CI); sealed books take the next free numbers when they merge.
- Attachments: `PUT/GET/DELETE /api/vaults/:vault/files/*path` + list (SPEC.md "Files", `server/docs/FILES.md`); `LUMI_MAX_FILE_MB` (default 25). WS: `LUMI_WS_MAX_USER_CONNECTIONS` (default 32).
- Opt-in env: `LUMI_PUBLISH_ENABLED` (serve publish mirrors), `LUMI_METRICS_ADDR` (Prometheus listener; keep it on loopback), `LUMI_METRICS_VAULT_LABELS` (per-vault labels), `LUMI_MIRROR_ERASURE_SLA` (default `24h`; older pending deletes flag `erasure_lagging`).
- `third_party/y-crdt/`: submodule, yrs v0.26.0. libyrs is built from `third_party/y-crdt-patched/` (gitignored copy of the submodule + `server/patches/yrs/*.patch`: pending-delete range, surrogate-pair splits as U+FFFD, pending data in state diffs; `scripts/yrs-patched-src.sh`, used by `make libyrs` and the Dockerfile). A local darwin `libyrs.a` built before these patches fails `internal/crdt/pending_test.go`.

## Local tooling (owner's Mac)
- **Server cgo tests:** use `GOTOOLCHAIN=go1.26.12` (go.mod's toolchain, same as CI). Since Go 1.26.x, cmd/go rejects archives in `#cgo LDFLAGS` with LLVM bitcode sections, and the Rust std objects inside `libyrs.a` embed it, so `make libyrs` (and the Dockerfile/CI) run `scripts/strip-lto.sh` (llvm-objcopy from rustup `llvm-tools`). An unstripped `libyrs.a` fails with `disallowed LTO section __LLVM,__bitcode`; without cargo locally, strip it with llvm-objcopy in a `rust:1.100.0-bookworm` container. Worktrees need `internal/crdt/lib` and `include` copied from the main checkout.
