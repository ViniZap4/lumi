# lumi — v2 product & architecture spec

Status: locked product spec, pending implementation. Supersedes the data and auth model described in CLAUDE.md (which still describes v1).

## Overview

lumi v2 reframes the product around **vaults** — Obsidian-style portable note collections that may be local-only or bound to a server for collaboration. The server becomes a multi-tenant vault host with per-vault custom roles. Multiple users can co-edit notes inside a vault in real time via Yjs CRDT, while the filesystem (markdown + YAML frontmatter) remains the source of truth for what's on disk; the CRDT is the operational projection used to merge concurrent edits.

## Pillars

Every design and implementation decision is evaluated against these seven pillars, in this priority order when trade-offs arise:

1. **Security first / LGPD compliance** — privacy by design. Brazilian LGPD requirements (data minimisation, consent on register, right of access, right of erasure, right of rectification, audit log, encryption in transit) are hard constraints. See [LGPD compliance](#lgpd-compliance).
2. **Performance** — Fiber + Postgres + Yjs picked for low p95 latency on collab paths. Targets: cold-start <1s, note-open <200ms p95, CRDT update echo <50ms p95 within a region.
3. **DX (developer experience)** — clean module boundaries, sqlc for type-safe SQL, structured logging with request IDs, OpenAPI generation, dev hot-reload, scriptable ops CLI.
4. **Scale** — stateless server (sessions in Postgres), horizontal-ready behind sticky load balancer, CRDT log compaction bounded, no per-process state that prevents replicas.
5. **UX** — multi-vault multi-server clients, invite-link first-signup, presence/awareness, vault portability (export/import), offline-tolerant local-only vaults.
6. **UI** — keyboard-first, vim mode where applicable, 12 shared themes, sensible defaults, no jank on collab updates.
7. **QA** — supersede v1's "no automated tests" rule for security-critical and CRDT paths. See [Testing strategy](#testing-strategy).

When a feature trades against more than one pillar, document the trade-off in the relevant section or PR.

## Locked decisions

| Area | Decision |
|---|---|
| Unit of organisation | Vault (Obsidian-vault metaphor): a self-contained directory of markdown notes |
| Vault storage | Filesystem (markdown + YAML); CRDT-FS sync via watcher diff-merge |
| Vault modes | Local-only (no server) **or** server-bound (collaborative) |
| Server role | Multi-tenant vault host; per-vault membership and roles |
| Conflict resolution | Real-time CRDT — **Yjs** (server engine: `yrs` Rust core via cgo) |
| TUI collab semantics | **Snapshot edit + diff sync** — TUI fetches current text, edits in `$EDITOR`, server diffs into the live CRDT on save |
| Web collab semantics | Live Yjs over WebSocket, awareness/presence (cursors, names) |
| Identity | **Independent per-server accounts**; username + password; sessions in Postgres |
| Signup flow | **Invite-link first-signup** — recipient registers and joins target vault in one step |
| Server-side store | Postgres (users, vaults, members, roles, invites, Yjs state log, metadata) |
| Roles | **Custom per-vault**; v1 ships with seed templates: Admin, Editor, Viewer, Commenter (Commenter equivalent to Viewer until comments ship) |
| Multi-server clients | TUI and web both track multiple vaults; each vault has independent server binding and account |
| HTTP framework | Fiber (server rewrite) |
| Migration of v1 data | Auto: prompt for admin credentials, create `personal` vault on the local server, move existing notes |
| Backwards compatibility | None — v2 is a clean break from v1 single-password model |

## Vault model

A vault is a directory that the user manages on their own filesystem. lumi never owns the vault location; users may keep vaults in iCloud, Syncthing, Git, etc. as they would Obsidian.

### Vault on disk

```
<vault-dir>/
  .lumi/
    vault.yaml          # id, name, slug, server-link, members snapshot (when synced)
    cache/
      yjs/<note-id>.bin # last-known CRDT state (rebuildable)
      search.idx        # search index
    config.yaml         # local prefs scoped to this vault (theme, editor, etc.)
  <note-id>.md          # markdown notes — same format as v1
  <subfolder>/
    <note-id>.md
```

`.lumi/vault.yaml` shape:

```yaml
id: 8c5a1d9f-...                    # uuid; stable across moves
name: Work team
slug: work-team
created_at: 2026-04-28T10:00:00Z

# optional: present iff vault is bound to a server
server:
  url: https://lumi.work.com
  vault_id: 8c5a1d9f-...            # server's id for this vault (matches local)
  last_synced_at: 2026-04-28T10:05:00Z

# cached locally; server is authoritative when bound
members:
  - username: alice
    role: Admin
  - username: bob
    role: Editor

# v1 seed roles, plus any custom additions cached
roles:
  Admin:        { capabilities: [vault.*, note.*, members.*, roles.*] }
  Editor:       { capabilities: [note.read, note.create, note.edit, note.delete] }
  Viewer:       { capabilities: [note.read] }
  Commenter:    { capabilities: [note.read, note.comment] }   # comment.* ops, SPEC-QUADRO-VIVO §10
```

For a local-only vault, the `server`, `members`, and `roles` sections are absent or trivial.

### Note files

**Normative** (2026-12-22) for the server, the spec planners and every client: how a `.md` file is read and written. Not all of them follow it yet; the vectors (`spec/vectors/notefile`, `spec/vectors/links`, `spec/vectors/search`) come next. Canvases are not covered (CRDT-CLIENT-PROTOCOL §13), except by NF14 and NF15. The rendering of the body is `docs/SPEC-LFM.md`.

A note file is, in this order: an optional byte order mark (BOM, U+FEFF), an optional **header** (YAML between two fences), and the **body**. The file is UTF-8; one that is not is not edited.

**Reading**

- **NF1 Lines.** A line ends with `\n` or `\r\n`. A lone `\r` ends no line. Offsets count the bytes that are there: a header with `\r\n` moves no byte of itself into the body, nor of the body into itself.
- **NF2 BOM.** One BOM at the start of the file belongs to neither the header nor the body. It does not hide a header. It is never sent to a server as part of a body, and never enters the CRDT. Edits are planned on the text without it.
- **NF3 Fences.** The header opens when the first line is `---`, with nothing after it but spaces or tabs. It closes at the next line that is `---`, again with nothing after it but spaces or tabs. The first such line closes, also inside what looks like a YAML text; `...` does not. The cut looks at lines only and never depends on a YAML parser, so every program cuts a file in the same place. Blanks **before** the dashes make no fence, and an empty line before the opening one means there is no header. A header may be empty.
  - **A new cut is not an edit.** A program that adopts these rules may hold a text it made with an older cut: a sync base, a draft, a replica. It compares the file, cut the older way, with that text first. A difference that only the cut makes is never sent, and never written to a file; the program takes the new cut as its base and goes on.
- **NF4 No closing fence.** Then there is no header: all of it is body. This is never an error, on import either.
- **NF5 Separator.** One empty line right after the closing fence belongs to the header, not to the body. Only one: a second is the body's first line. A line with blanks in it is not empty.
- **NF6 Unreadable header.** A block that is closed but is not a YAML mapping (bad YAML, a list, a key twice) is still the header, never body text. The note opens, with the id and title it would have without a header. Its bytes stay, and a change to one of its keys is refused. An import answers `invalid_frontmatter`.
- **NF7 Id.** The id is the **text of the scalar as written**, without its quotes and the blanks around it: `007` is `007`, not 7, and `010` is not 8. The same holds for what YAML would call a float, a date or a boolean (`009`, `1e3`, `2026-02-16`, `true`). An `id` that is there but empty, `null`, a list, a map or not in the form of an id names no note: an import answers `invalid_id` instead of choosing one.
  - lumi writes an id that YAML could read as something else in quotes (`id: "007"`).
  - A server that read `007` as `7` keeps that note. A client whose record says `7` and whose file says `007` compares the two by value before it calls them two notes. An exact match always wins. A match by value counts only when exactly one file fits; with several it ties none of them.
- **NF8 A file without an id** gets one from its book-relative **path** without `.md`: lower case (one character for one, the simple Unicode mapping, by no language's rules: `İ` is `i`), every run of characters outside `a-z0-9` becomes one `-`, no `-` at the ends, at most 80 characters (then again no `-` at the end), `untitled` when nothing is left. `Pasta/Minha nota-ação.md` is `pasta-minha-nota-a-o`. Canvases follow CRDT-CLIENT-PROTOCOL §13.
  - On a client this id is a guess. The server's answer replaces it. It is not written in the file, and does not by itself tie a file to a note on a server. Two files may have the same one, so a client never uses it alone to tell two open notes apart.
- **NF9 Title and tags.** The title is the header's `title`, its text as written, when it is a scalar and not blank (`title: 123` is `123`), without the blanks around it. `title: null`, `~` or nothing is no title. Else it is the file name without its extension, unchanged: no capitals, no `-` turned into a blank. A heading in the body is never the title. `tags` is a list. A scalar is a list cut at the commas: `casa nova, b` is two tags. Each tag loses the blanks around it and one leading `#`; empty ones are left out.

**Writing**

- **NF10 What was not changed keeps its bytes.** No program may, on a save, a sync, a move or a mirror write:
  - rewrite a header it did not change, or more of it than the lines of the keys it changed: comments, key order, quotes, blank lines, unknown keys, the fences as they are written and the separator stay;
  - trim the body, at the start or at the end: the indentation of the first line and the blanks after the last word are text;
  - change line endings. A new line in the header ends like the header's first line; one in the body like most of the body's lines (on a tie, like its first). A body with no line ending takes the header's, and a file with none takes `\n`. An editor that knows only `\n` gives back the endings of the lines that were not touched;
  - drop or add the BOM;
  - add or remove a line ending at the end of the file.
- **NF11 New files and headers.** A file lumi creates has no BOM, ends its lines with `\n`, its body with exactly one, and has a bare `---` as both fences. The separator (NF5) follows the header, also in a note without a body: that file ends with `---` and one empty line. lumi never writes blanks after a fence.
- **NF12 What is written reads back the same.** Reading the file again gives the same header and body, with one exception: a body that starts with U+FEFF, in a file with no BOM and no header, loses that character, because it would become the file's BOM. So a body set on a file without a header, when it would itself be read as one, gets one empty line before it. A body that starts with an empty line gets the separator (NF5) if the file has none. A closing fence that ends the file gets a line ending before a body.
- **NF13 Stamps and ids** (decided 2026-12-22). A key or a header is added only by what asks for it:
  - **A save adds nothing.** A live edit, a `PATCH` of the body or an op on the body changes `updated_at` when the header has it. It never adds `updated_at`, an `id` or a header to a file that has none.
  - **A change of tags, title or another property adds only what was asked.** In a file without a header it makes one with that key alone; in a file without an `id` or `updated_at` it adds neither.
  - **An `id` is written** in these cases only:
    - a program creates the file: the new note has its `id`;
    - an import has to change the file's text anyway: the server writes the `id` with that change. Any other import keeps the text byte for byte, so a file without an `id` stays without one, also when `keep_both` puts it at another path;
    - **always when a note goes into a restricted folder and gets an opaque id** (SPEC-ENTERPRISE §8.7): moved in, imported there, or covered by a new or widened rule. A file without a header gets one with the `id` alone. This is for security: without the `id` in the file, an old copy could not be told from another note.
  - **Given up on purpose:** a plain file without an `id` that is copied elsewhere and imported again is a new note. Nothing ties it to the first.
  - Canvases have no header and are not covered.
  - *Known differences (2026-12-22), to be removed:*
    - The terminal (`RenderFrontmatter`) and the Mac (`LinkServerText.render`) add the `id` themselves when they write the server's version of a note whose header has none. In a file that has no header yet, the terminal also adds the title and dates from the note list when the server's header has no title; a new file gets a whole header from it even when the server's note has none.
    - The server adds `id` and `updated_at`, and so a header, when it writes a live edit or a changed body to the file. It also adds a missing `id` when it writes a header change that came from another server (federation).

**Links and search**

- **NF14 A link that climbs out of the book names nothing.** This is any link, embed or wikilink whose path has at some point more `..` than folders to leave: `../x.md` in a note at the root, and `../../livro/x.md` even when `livro` is this book's own folder. Before the path is read, a Markdown link loses its backslash escapes; then every kind is percent-decoded, and a `\` that is left counts as `/`. It is not cut at the root, not searched by name, never followed, and offers no note to create. No move or conversion rewrites it. A `../` that stays inside the book is an ordinary link and opens.
- **NF15 Search** compares in lower case after decomposition (NFD) without the marks U+0300–U+036F: `acao` finds `Ação`, however its accents are stored. Other marks stay. Every word of the query must be in the note, in any order; words between `"…"` stand side by side. Title, tags, path and body are searched, the header's YAML is not. The terminal's search bar MAY tell capitals apart when the query has one.

### Vault lifecycle commands (TUI + CLI surface)

- `lumi vault create <dir>` — initialise a local-only vault at `<dir>`
- `lumi vault link <dir> <server-url>` — bind an existing local vault to a server (creates the vault server-side from local content)
- `lumi vault clone <server-url>/<slug> <dir>` — pull a server-hosted vault to a local directory
- `lumi vault unlink <dir>` — drop server binding; keep files
- `lumi vault export <dir> <out.tar.gz>` — bundle vault for portability
- `lumi vault import <archive> <dir>` — restore from bundle
- `lumi vault list` — list known vaults (from `~/.config/lumi/vaults.yaml`)

## Client architecture

### Multi-vault, multi-server clients

Both TUI and web client maintain a list of vaults, each independently bound. The web client runs in a browser served by *one* server but can address vaults hosted on *other* servers via cross-origin requests (server CSP and CORS configured per deployment).

`~/.config/lumi/vaults.yaml`:

```yaml
vaults:
  - path: ~/notes/personal
    server: null
  - path: ~/notes/work
    server: https://lumi.work.com
    account: alice@lumi.work.com    # references servers.yaml
  - path: ~/notes/side-project
    server: https://notes.friend.org
    account: alice2@notes.friend.org
```

`~/.config/lumi/servers.yaml`:

```yaml
servers:
  - url: https://lumi.work.com
    accounts:
      - username: alice
        session_token: <opaque>
        expires_at: 2026-05-28T10:00:00Z
  - url: https://notes.friend.org
    accounts:
      - username: alice2
        session_token: <opaque>
        expires_at: 2026-05-28T10:00:00Z
```

Each server account is independent. There is no central identity.

### Web client running

The web client serves itself from the server it lives on, but treats that server like any other. A user can log in to multiple servers concurrently (separate session tokens stored client-side in `localStorage`, partitioned by server origin).

## Server architecture

### Stack

- Go 1.23+
- Fiber v3 (HTTP) + `github.com/gofiber/contrib/websocket`
- Postgres 16+
- `yrs` (Yjs Rust core) via cgo bindings for CRDT state management
- `fsnotify` for filesystem watching
- `bcrypt` for password hashing; `argon2id` is acceptable if perf permits
- `crypto/rand` for token issuance; `crypto/subtle` for constant-time comparisons

### Layout (`lumi-server` repo)

```
cmd/lumi-server/main.go
internal/
  auth/         # session tokens, login, password hashing
  users/        # user CRUD
  vaults/       # vault CRUD, membership, roles
  invites/      # invite link generation + acceptance
  notes/        # note metadata; thin wrapper around fs + crdt
  crdt/         # yrs cgo binding, doc registry, sync protocol
  storage/
    fs/         # filesystem read/write, atomic rename, safe-join
    pg/         # postgres queries (sqlc-generated or hand)
    watcher/    # fsnotify → diff-merge into CRDT
  ws/           # WS hub: per-vault rooms, awareness fanout
  api/          # Fiber route registration, middleware
  config/       # env parsing, defaults
  migrations/   # SQL files
```

### Data model (Postgres)

```sql
-- Identity
CREATE TABLE users (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username        TEXT NOT NULL UNIQUE,
  password_hash   TEXT NOT NULL,
  display_name    TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE sessions (
  token           TEXT PRIMARY KEY,           -- 32-byte random hex
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at      TIMESTAMPTZ NOT NULL,
  last_used_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX ON sessions (user_id);
CREATE INDEX ON sessions (expires_at);

-- Vaults
CREATE TABLE vaults (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug            TEXT NOT NULL UNIQUE,        -- url-safe; matches FS dir name
  name            TEXT NOT NULL,
  created_by      UUID NOT NULL REFERENCES users(id),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE vault_roles (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vault_id        UUID NOT NULL REFERENCES vaults(id) ON DELETE CASCADE,
  name            TEXT NOT NULL,               -- 'Admin', 'Editor', custom names...
  capabilities    JSONB NOT NULL,              -- array of capability strings
  is_seed         BOOL NOT NULL DEFAULT FALSE, -- locks the four built-in roles from rename/delete
  UNIQUE (vault_id, name)
);

CREATE TABLE vault_members (
  vault_id        UUID NOT NULL REFERENCES vaults(id) ON DELETE CASCADE,
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role_id         UUID NOT NULL REFERENCES vault_roles(id),
  joined_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (vault_id, user_id)
);

CREATE TABLE invites (
  token           TEXT PRIMARY KEY,            -- short opaque
  vault_id        UUID NOT NULL REFERENCES vaults(id) ON DELETE CASCADE,
  inviter_user_id UUID NOT NULL REFERENCES users(id),
  role_id         UUID NOT NULL REFERENCES vault_roles(id),
  email_hint      TEXT,                        -- optional, for UX
  max_uses        INT NOT NULL DEFAULT 1,
  use_count       INT NOT NULL DEFAULT 0,
  expires_at      TIMESTAMPTZ NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revoked_at      TIMESTAMPTZ
);

-- Notes (metadata; full content lives on FS)
CREATE TABLE notes (
  id              TEXT PRIMARY KEY,            -- vault-scoped id from filename
  vault_id        UUID NOT NULL REFERENCES vaults(id) ON DELETE CASCADE,
  path            TEXT NOT NULL,               -- relative path inside vault
  title           TEXT NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL,
  updated_at      TIMESTAMPTZ NOT NULL,
  UNIQUE (vault_id, path)
);
CREATE INDEX ON notes (vault_id);

-- CRDT state
CREATE TABLE note_yjs_snapshots (
  note_id         TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE,
  state           BYTEA NOT NULL,              -- compacted yjs state vector + doc
  snapshotted_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE note_yjs_updates (
  id              BIGSERIAL PRIMARY KEY,
  note_id         TEXT NOT NULL REFERENCES notes(id) ON DELETE CASCADE,
  update          BYTEA NOT NULL,              -- yjs incremental update
  origin_user_id  UUID REFERENCES users(id),
  origin_kind     TEXT NOT NULL,               -- 'web', 'tui-diff', 'fs-watcher'
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX ON note_yjs_updates (note_id, id);

-- Audit
CREATE TABLE audit_log (
  id              BIGSERIAL PRIMARY KEY,
  user_id         UUID REFERENCES users(id) ON DELETE SET NULL, -- nullified on user erasure; row retained
  vault_id        UUID REFERENCES vaults(id) ON DELETE SET NULL,
  action          TEXT NOT NULL,               -- see action vocabulary below
  payload         JSONB,                       -- redacted on user erasure (free-text scrubbed)
  ip              INET,                        -- captured at action time; nullified on user erasure
  user_agent      TEXT,                        -- nullified on user erasure
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX ON audit_log (user_id, created_at DESC);
CREATE INDEX ON audit_log (vault_id, created_at DESC);
CREATE INDEX ON audit_log (action, created_at DESC);

-- LGPD consent ledger: every consent acceptance is a new row (immutable)
CREATE TABLE user_consents (
  id              BIGSERIAL PRIMARY KEY,
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  tos_version     TEXT NOT NULL,
  privacy_version TEXT NOT NULL,
  accepted_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ip              INET,
  user_agent      TEXT
);
CREATE INDEX ON user_consents (user_id, accepted_at DESC);

-- LGPD-relevant actions (action vocabulary in audit_log):
--   auth.login, auth.login_failed, auth.logout, auth.register, auth.password_change,
--   user.update, user.delete, user.export_request,
--   vault.create, vault.delete, vault.update,
--   member.invite, member.add, member.remove, member.role_change,
--   role.create, role.update, role.delete,
--   invite.create, invite.accept, invite.revoke,
--   consent.accept, consent.update,
--   note.create, note.delete   (note.edit is high-volume; only edit-session-start logged)
```

### Capability vocabulary

Used in `vault_roles.capabilities` JSONB:

```
note.read             # see and download notes
note.create
note.edit
note.delete
note.move
members.invite        # create invite links
members.manage        # change roles, remove members
roles.manage          # create/edit/delete custom roles
vault.manage          # rename vault, delete vault, manage settings
vault.export          # export the book (SPEC-ESPELHO-SELADO mirrors keep it)
vault.federate        # create federation invites and links
audit.read            # view vault audit log
folder.manage         # manage restricted folders (docs/SPEC-ENTERPRISE.md §8)
book.kind             # change the book kind and owning group (docs/SPEC-ENTERPRISE.md §5.4)
```

`note.comment` (SPEC-QUADRO-VIVO §10) writes comments through the `comment.*` ops. `folder.manage` and `book.kind` were added by `docs/SPEC-ENTERPRISE.md` (2026-12-14); both are granted by `*` (the seed Admin) and by no other seed role.

Wildcards (`note.*`, `members.*`, `*`) are expanded at check time. Seed roles:

| Role | Capabilities |
|---|---|
| Admin | `*` |
| Editor | `note.read, note.create, note.edit, note.delete, note.move` |
| Viewer | `note.read` |
| Commenter | `note.read, note.comment` (`comment.*` ops; SPEC-QUADRO-VIVO §10) |

Seed roles are flagged `is_seed = TRUE` and cannot be renamed/deleted from the API; their capability sets are also fixed (administrators can introduce new custom roles for variations).

**Enterprise access (docs/SPEC-ENTERPRISE.md §6).** With an organization, a user's capabilities in a book are the **union** of their direct role (`vault_members`), the owner's Admin, every group grant that reaches them (`book_grants`, inherited down the group tree unless `no_inherit`), the organization grant (never for guests) and, on a group book, Admin for the owning group's owners; then the ceilings intersect: archived (`note.read, vault.export, audit.read`), read-only book (`note.read, note.comment, vault.export` for anyone without `vault.manage`), mirror (`note.read, vault.export`) and agent tokens (SPEC-AI §3.2). Restricted folders then decide, per path, whether a note exists at all for the caller (§8). Without an organization nothing changes: the effective role is the direct role, as above.

### Enterprise tables (docs/SPEC-ENTERPRISE.md §17)

Added by the enterprise waves, numbered at merge: `organizations` (zero or one row), `org_members`, `groups` (`parent_id`, depth ≤ 5), `group_members` (`owner|maintainer|member`, manual or IdP-marked), `book_grants` (`group|org|remote_group` subjects; users stay in `vault_members`), `access_history`; `vaults.kind` (`standard|personal|group|org`, default `standard`), `vaults.owner_group_id`, `vaults.read_only`; `folder_rules`, `folder_acl`; `identity_providers`, `external_identities` (unique `(issuer, subject)`), `group_mappings`, `sso_states`, `device_codes`; `mfa_factors`, `recovery_codes`; `trusted_servers`; plus `users.email`, `users.email_verified_at`, `users.password_set`, `sessions.auth_method`, `sessions.restricted`, `sessions.step_up_at`, `note_tombstones.reason`/`old_path`. A server whose `organizations` table is empty and that configures no provider, folder rule or policy behaves exactly as before.

### CRDT integration

#### Engine

`yrs` (the Rust Yjs reimplementation maintained by the Yjs team) compiled as a static library and exposed via cgo. A thin Go wrapper in `internal/crdt` provides:

```go
type Doc interface {
    ApplyUpdate(update []byte) error
    Encode() []byte                       // full state
    EncodeStateAsUpdate(sv []byte) []byte // delta for sync
    Text() string                         // rendered markdown
    ApplyDiff(old, new string) error      // text-level diff applied as Yjs ops
    Close()
}

type Registry interface {
    Get(noteID string) (Doc, error)       // load from snapshot+log on first access
    Persist(noteID string) error          // compact updates → snapshot
}
```

#### Persistence

Per-note: a single compacted snapshot in `note_yjs_snapshots` plus an append-only log in `note_yjs_updates`. A background compactor folds the log into the snapshot whenever the log exceeds 200 entries or 1 MB. On cold start, the doc is reconstructed from snapshot + replayed updates.

Live write path (wsync hub):
- **Persist before broadcast.** An update is broadcast, counted in the feed and mirrored to disk only after its `note_yjs_updates` row is durable. A failed append is never broadcast; the writer gets the error.
- **Group commit.** Updates are queued under the note's room lock (so each note's log keeps the apply order) and appended by a small set of sharded committers in one multi-row `INSERT`. An idle server writes each update at once; under load a committer lingers for about half a commit, never more than 4 ms. A failing batch is retried row by row.
- **Durable on acknowledgement.** The writer waits for its row, so a WebSocket reader still persists each update before it reads the next frame (CRDT client protocol §12.6), and `GET …/state-vector` waits for in-flight commits before it reads the state vector.
- **Log counters in memory.** The room seeds the log size from the rows it replays at load and counts each commit, so the live path never runs `COUNT`. Crossing a threshold starts one background compaction that verifies the size first. After a failed append, the next successful commit forces a compaction so the snapshot carries the change.
- **Planned edits.** Server-side ops apply ranged edits (`Edit{Pos, Del, Ins}`, UTF-16 code units, ascending and disjoint, never splitting a surrogate pair) computed from the current text under the room lock, in one yrs transaction, with a server-derived `op:*`/`ai:*` origin.

#### FS-CRDT sync

1. **CRDT → FS** (write): every `Doc` mutation enqueues a write to `<vault>/<note-id>.md` via the FS writer. Writer tags the inode with a marker (`xattr` or in-memory map keyed by `(path, mtime, hash)`) so the watcher can identify self-writes.
2. **FS → CRDT** (external edit): the watcher observes a write whose marker doesn't match. It reads the new file content, computes a textual diff against the current `Doc.Text()`, and applies it via `ApplyDiff`. Live collaborators see the change as ordinary CRDT operations. Mid-flight remote edits are preserved.

#### Sync protocol

- **Web client**: standard Yjs sync protocol over WebSocket. Each note gets a "room" `(vault-id, note-id)`. Awareness messages carry user color + cursor offsets. Server is a relay + persistence layer.
- **TUI**: REST-only.
  - `GET /api/vaults/:vault/notes/:id/snapshot` → returns `{ text, vector_clock }`
  - `POST /api/vaults/:vault/notes/:id/diff { base_clock, diff }` → server applies the diff against current state; if the doc has advanced, the diff is replayed against the *current* text (not the base), preserving concurrent edits.

### Auth & sessions

- Login: `POST /api/auth/login { username, password, client? }` → `{ token, user, expires_at }`. `client` (`web` | `tui` | `apple` | `cli`, default `cli`; also on register and device-link redeem) is stored with the session; the ops executor derives the `op:<client>` origin from it (SPEC-OPS §10.5). `bcrypt.CompareHashAndPassword`; constant-time at every layer.
- Login refusals (as implemented, 2026-11-25). After 10 consecutive wrong passwords an account locks for 2^(n−10) s, up to 15 min (`failed_logins`, `locked_until`).
  - Unknown user, wrong password and disabled account: always `401 {"error":"invalid_credentials"}`, after the same bcrypt cost.
  - Locked account, **right** password: `423 {"error":"account_locked","retry_after":<seconds>}` plus a `Retry-After` header; no session is issued. Only someone who proved the password learns about the lock.
  - Locked account, wrong password: still `401 invalid_credentials`. The attempt neither reveals the lock nor extends it.
  - Rate limit: `429 {"error":"rate_limited", …}` with `Retry-After`.
  - Admin panel login (`POST /admin/v1/session`): the same rules, but the `423` goes only to a **server admin** with the right password; a locked non-admin gets the generic `401`.
- Session token: 32 bytes random, hex-encoded, stored in Postgres. TTL: 30 days, sliding (`last_used_at` extends).
- Logout: `POST /api/auth/logout` deletes the session row.
- Single sign-on, device flow and MFA (docs/SPEC-ENTERPRISE.md §9–§13): OIDC (code + PKCE) and a GitHub OAuth adapter, accounts linked by `(issuer, sub)` only, lumi's own device flow for the TUI (`POST /api/auth/device/code`, `/device/token`), TOTP and WebAuthn under an org policy, and a `password_login` policy that can only be tightened from a working SSO admin session. Sessions issued after SSO or the device flow are ordinary lumi sessions with `auth_method` recorded.
- Server-admin bootstrap: first run prompts for admin username/password (interactive on TTY, or via env `LUMI_ADMIN_USERNAME` + `LUMI_ADMIN_PASSWORD` in non-interactive mode). Creates user, creates `personal` vault, migrates existing v1 notes if present.

### LGPD compliance

Lumi handles personal data (usernames, display names, optional email, note content). Brazilian LGPD requires concrete user-facing controls; v2 ships these as first-class:

- **Consent on registration** — `POST /api/auth/register` requires `consent: { tos_version, privacy_version, accepted_at }`. Server records the acknowledgment in `user_consents` (immutable ledger). Without consent fields, registration fails with `400 consent_required`.
- **Right of access (Art. 18, II)** — `GET /api/users/me/export` streams `application/zip` containing the user's profile, all notes from vaults they own (or have a `vault.export` capability for), audit log entries about themselves, consent history, and a top-level `manifest.json`. Rate-limited to 1/day/user; logged as `user.export_request`.
- **Right of rectification (Art. 18, III)** — `PATCH /api/users/me` updates display name; `POST /api/users/me/password` changes password (with old-password challenge). Username changes are restricted (unique constraint, audited).
- **Right of erasure (Art. 18, VI)** — `DELETE /api/users/me` requires password confirmation. Cascade rules:
  - Sessions: hard-deleted.
  - Vault memberships where user is **not** sole admin: removed; vault retained.
  - Vaults where user is **sole** admin: API returns `409 sole_admin_vaults` listing them; client must transfer ownership or explicitly opt-in to vault deletion via `?delete_sole_admin_vaults=true`.
  - Personal vaults (sole-admin and never shared): hard-deleted including FS dirs and Postgres rows.
  - Notes inside retained vaults: kept (vault content is shared property of remaining members).
  - `audit_log` entries: `user_id` nullified, `ip`/`user_agent` nullified, free-text `payload` fields scrubbed; rows retained for audit integrity.
  - `user_consents`: hard-deleted (cascade via FK).
- **Audit log** — see action vocabulary in the schema. Default retention 90 days; configurable via `LUMI_AUDIT_RETENTION_DAYS`. Background job purges expired rows nightly.
- **Data minimisation** — registration requires only `username`, `password`, `consent`. `display_name` and `email` (recovery) are optional, user-supplied.
- **Encryption in transit** — TLS required in production. `LUMI_REQUIRE_TLS=true` (default) refuses unencrypted listeners except on `127.0.0.1`.
- **Encryption at rest** — out-of-scope for application layer; deployments are expected to use disk-level encryption (LUKS / EBS / etc.). Application logs use a redaction filter for `password`, `token`, `email`, `ip` fields.
- **Bearer credentials** — session tokens are bearer credentials; documented as such in privacy policy template. No tracking cookies, no third-party analytics in shipped clients.
- **Data portability** — export format is JSON manifest + plain markdown files in a zip. No proprietary lock-in.
- **Privacy policy + ToS** — operators publish their own. The web client surfaces consent screens with operator-provided URLs; document version strings are recorded per consent. Endpoints: `GET /api/legal/tos`, `GET /api/legal/privacy` proxy to operator-configured URLs.
- **Data residency** — operator concern; documented in deploy guide. Lumi never phones home.

### Invite + signup flow

1. Vault admin: `POST /api/vaults/:vault/invites { role_id, max_uses, expires_at }` → `{ token, url }`. URL: `https://server/invite/<token>`.
2. Recipient opens URL, web client renders signup-and-join screen showing inviter, vault name, role.
3. Recipient submits `{ token, username, password, display_name }`. Server: validates token → creates user → creates membership with the invite's role → returns session token. One round trip.
4. Existing-user case: same URL surfaces a "log in to join" alternative; `POST /api/invites/:token/accept` with auth header attaches membership.
5. Server-admin policy: a deploy-time env var `LUMI_REGISTRATION = invite-only | open` controls whether non-invited signups are accepted. Default: `invite-only`.

### Files (attachments v1)

Binary files (images, media, PDF) live in the book directory as ordinary files, outside the CRDT. The filesystem is the source of truth for their bytes; Postgres (`vault_files`, migration 0016) only logs each API write at a vault seq so the feed and `/changes` can announce it.

**Paths.** Book-relative, the note path rules minus the note extension: UTF-8, at most 1024 bytes, no leading `/`, no backslash, NUL or control characters, no empty segment, no segment starting with `.` (so never `.`, `..`, a hidden file or `.lumi/`), no segment with leading/trailing spaces. The URL carries the path percent-encoded per segment (`attachments/colado%202.png`); the server decodes exactly once. A symlinked file is refused, and a parent that resolves outside the book or under a dot directory is refused (`fs.SafeJoin` + resolved-parent check).

**Allowlist.** Extension (case-insensitive) AND content signature must agree, else `415 {"error":"unsupported_type"}`:

| Extensions | Content-Type served | Signature |
|---|---|---|
| png | image/png | `\x89PNG\r\n\x1a\n` |
| jpg, jpeg | image/jpeg | `FF D8 FF` |
| gif | image/gif | `GIF87a` / `GIF89a` |
| webp | image/webp | `RIFF....WEBP` |
| avif | image/avif | ISO BMFF `ftyp` with brand `avif`/`avis` |
| mp4 / m4a | video/mp4 / audio/mp4 | ISO BMFF `ftyp` (not an image or `qt  ` brand) |
| mov | video/quicktime | `ftyp` or a leading QuickTime atom |
| webm | video/webm | EBML `1A 45 DF A3` |
| mp3 | audio/mpeg | `ID3` or an MPEG frame sync |
| ogg | audio/ogg | `OggS` |
| wav | audio/wav | `RIFF....WAVE` |
| pdf | application/pdf | `%PDF-` |

No SVG, HTML or anything scriptable in v1. Notes (`.md`, `.canvas`) are never reachable through these routes (415): they go through the notes API and the CRDT.

**PUT** `/api/vaults/:vault/files/*path`, raw body, any `Content-Type` (the stored type comes from the extension). Capabilities: membership first (non-members get 403 before any path is looked at), then `note.create` for a new path, `note.edit` to overwrite; a caller without `note.edit` can only ever create (the write is create-only even if the path appears meanwhile). `If-None-Match: *` makes the write create-only: an existing path → `412 {"error":"exists"}` (clients retry with a ` 2`, ` 3` suffix). Size limit `LUMI_MAX_FILE_MB` (default 25): a larger `Content-Length` → `413 {"error":"file_too_large","max_bytes":N}` before reading; a chunked body is cut at the limit with the same 413. The body streams into a hidden temp file in the destination directory (`.lumi-upload-*`), is sniffed and hashed on the way, and lands with one rename (a hard link for create-only writes, so two racing creates cannot both win). Response `201` (created) or `200` (replaced): `{"path","size","mime","sha256","updated_at"}` plus `ETag`.

**GET** `/api/vaults/:vault/files/*path` (and HEAD), `note.read` (Viewers and mirror books included). Headers: the exact `Content-Type` above, `X-Content-Type-Options: nosniff`, `Content-Security-Policy: default-src 'none'; sandbox`, `Content-Disposition: inline`, `Cache-Control: private, no-cache`, `ETag: "<sha256 hex>"` (strong), `Accept-Ranges: bytes`, `Last-Modified`. `If-None-Match` matching → 304. One `Range: bytes=a-b | a- | -n` → 206 with `Content-Range`; several ranges → the whole file (200); unsatisfiable → `416` with `Content-Range: bytes */size`; `If-Range` with another validator → the whole file. Missing → 404. CORS exposes `ETag`, `Content-Range`, `Accept-Ranges`, `X-Lumi-Truncated` and allows `If-None-Match`, `If-Range`, `Range`.

**List** `GET /api/vaults/:vault/files?prefix=dir/`, `note.read`: a JSON array `[{"path","size","mime","sha256","updated_at"}]` in path order of every allow-listed file on disk under the book (files dropped on disk directly included; hidden entries, symlinks, notes and other types skipped). `prefix` is a plain string prefix of the path (validated like a path; `../` → 400). At most 10 000 entries; a cut listing sets `X-Lumi-Truncated: true`.

**DELETE** `/api/vaults/:vault/files/*path`, `note.delete` → 204; missing → 404.

**Feed and `/changes`.** Every PUT and DELETE bumps the vault seq (`vault.head` on the account feed, like a note change; no path ever goes over the feed). `GET /api/vaults/:vault/changes` gains a `"files"` array: `{"kind":"file","path","op":"put"|"delete","sha256","size","seq"}` (`sha256`/`size` only on put), merged in seq order with `notes` and `deleted` and counted in the same `limit`. **Clients advance their cursor to the highest `seq` across all three arrays.** Only the latest change of a path is kept; delete rows prune with note tombstones (30 days) and raise `tombstone_floor`. Files changed on disk behind the server's back are not logged (they show up in the next list) and the fs-watcher never imports them into the CRDT.

**Not in v1.** `lpk_` agent tokens (refused: not on the SPEC-AI allowlist, and session-only in the handler), SVG/HTML, federation / one-way mirrors / publish mirrors (files are not carried to peers yet; a mirror book only serves what is on its own disk; replica and mirror links gain attachments in wave E10, `docs/SPEC-ENTERPRISE.md` §14.8, normative, not built), vault copy of files, offline file cache in clients, quotas.

**Audit.** `file.put` `{path,size,sha256,mime,created}` and `file.delete` `{path,size}`.

### Site icons (favicon proxy)

Clients never contact a linked site themselves (privacy, CSP `img-src 'self' data: blob:`). The server fetches a site's icon for the signed-in user.

**GET** `/api/favicons/:host`, session only (`X-Lumi-Token`/Bearer session; `lpk_` agent tokens and anonymous callers are refused; the public reader always shows a generic globe). `:host` is a lowercase ASCII (punycoded) DNS name without port; IP literals, an all-numeric last label and invalid names → `400 {"error":"invalid_host"}`.
- **Fetch.** `https://<host>/favicon.ico`, then the homepage (HTML read up to 256 KB) for `<link rel="icon" | "shortcut icon" | "apple-touch-icon">`. Only http/https on ports 80/443; at most 3 redirects, each re-validated; 3 s per upstream request; image cap 64 KB; no cookies, no Referer, no env proxy.
- **SSRF guard.** The server resolves DNS itself and dials only the vetted address: loopback, private (RFC 1918, ULA), link-local, CGNAT/tailnet `100.64.0.0/10`, Tailscale `fd7a:115c:a1e0::/48`, unspecified, multicast, broadcast and the v4-mapped/NAT64/6to4 forms of these are refused, as are private suffixes (`.local`, `.internal`, `.lan`, `.home.arpa`, `.ts.net`, …).
- **Types.** Sniffed, served as is: `image/png`, `image/x-icon`, `image/gif`, `image/webp`, `image/jpeg`. SVG and everything else are refused.
- **200** headers: `Cache-Control: private, max-age=86400`, strong `ETag`, `X-Content-Type-Options: nosniff`, `Content-Security-Policy: default-src 'none'; sandbox`. `If-None-Match` → 304.
- **404** `{"error":"favicon_not_found"}` for no icon, a refused host or a failed fetch alike (no oracle about the internal network).
- **429** `{"error":"rate_limited"}` + `Retry-After`: 120 upstream lookups per user per minute (cache hits are free), 16 at once server-wide, one fetch per host at a time.
- **Cache.** On disk under `LUMI_FAVICON_CACHE_DIR` (default `$LUMI_ROOT/.cache/favicons`, outside every book), keyed by `sha256(host)`: 7 days for an icon, 1 day for "none". Logs carry the host only, never a URL path or query.

Clients: a setting "Mostrar ícones de sites nos links" (default on; off = globe). Web loads icons with the session into blob: URLs held in an in-memory LRU; Apple through URLSession with an in-memory cache. Local-only books (no account) always show the globe.

## API surface (REST, summary)

```
POST   /api/auth/login                      → session
POST   /api/auth/logout
POST   /api/auth/register                   → session (only if open registration)
POST   /api/invites/:token/accept           → session (or attaches membership if logged in)

GET    /api/favicons/:host                → site icon via the server (session only; SSRF-guarded, cached)

GET    /api/users/me
PATCH  /api/users/me                          → update display_name
POST   /api/users/me/password                 → change password (old-password challenge)
GET    /api/users/me/export                   → zip stream    (LGPD right of access; rate-limited 1/day)
DELETE /api/users/me                          → erasure       (LGPD right of erasure; password confirm)

GET    /api/legal/tos                         → current ToS version + body (operator-served)
GET    /api/legal/privacy                     → current Privacy version + body

GET    /api/vaults                          → vaults the user is a member of
POST   /api/vaults                          → create vault (caller becomes Admin)
GET    /api/vaults/:vault                   → vault detail (members, roles)
PATCH  /api/vaults/:vault                   → rename, etc.  (capability: vault.manage)
DELETE /api/vaults/:vault                   →                (capability: vault.manage)

GET    /api/vaults/:vault/members
PATCH  /api/vaults/:vault/members/:user     → change role     (capability: members.manage)
DELETE /api/vaults/:vault/members/:user     →                  (capability: members.manage)

GET    /api/vaults/:vault/roles
POST   /api/vaults/:vault/roles             → custom role     (capability: roles.manage)
PATCH  /api/vaults/:vault/roles/:role       →                  (capability: roles.manage)
DELETE /api/vaults/:vault/roles/:role       →                  (capability: roles.manage)

POST   /api/vaults/:vault/invites           → invite link    (capability: members.invite)
GET    /api/vaults/:vault/invites           → list           (capability: members.invite)
DELETE /api/vaults/:vault/invites/:token    → revoke

GET    /api/vaults/:vault/notes             → list (paginated)
POST   /api/vaults/:vault/notes             → create         (note.create; at the root only: see "Creating a note in a folder")
GET    /api/vaults/:vault/notes/:id         → metadata
GET    /api/vaults/:vault/notes/:id/content → rendered markdown text
GET    /api/vaults/:vault/notes/:id/snapshot→ { text, vector_clock }   (TUI)
POST   /api/vaults/:vault/notes/:id/diff    → apply diff               (TUI)
PATCH  /api/vaults/:vault/notes/:id         → rename, move
DELETE /api/vaults/:vault/notes/:id
GET    /api/vaults/:vault/notes/:id/outline → note.outline, ETag        (docs/SPEC-OPS.md §10.8)
GET    /api/vaults/:vault/notes/:id/structure → board.read | canvas.read, ETag
POST   /api/vaults/:vault/ops               → registry ops executor     (each op's caps; SPEC-OPS §10)
POST   /api/changesets/:id/revert           → undo an executor changeset (owner; an lpk_ only its own; SPEC-OPS §12)

POST   /api/agent-tokens                    → mint an lpk_ agent token, shown once (session only; docs/SPEC-AI.md §2)
GET    /api/agent-tokens                    → list (session only)
DELETE /api/agent-tokens/:id                → revoke (session only)
GET    /api/agent-tokens/self               → the lpk_'s own scope per book
GET    /api/vaults/:vault/ai-policy         → off | read | allowed, effective, shared, set_by (member)
PUT    /api/vaults/:vault/ai-policy         →                  (capability: vault.manage, session only)
GET    /api/ai/consents                     → AI consent ledger (session only; also /export, PUT, DELETE, DELETE /:id)
GET    /api/ai/confirmations                → pending agent-write confirmations (session only)
GET    /api/ai/confirmations/:id            → status (owner's session or the lpk_ that asked)
POST   /api/ai/confirmations/:id/approve    → a person decides (web/apple/tui session only; also /deny)

PUT    /api/vaults/:vault/files/*path       → upload raw bytes, 201 new / 200 replaced (note.create new, note.edit overwrite; session only)
GET    /api/vaults/:vault/files/*path       → bytes, ETag/304, Range         (note.read; see "Files (attachments v1)")
GET    /api/vaults/:vault/files?prefix=dir/ → [FileInfo]                     (note.read)
DELETE /api/vaults/:vault/files/*path       → 204                            (note.delete)

POST   /api/vaults/:vault/import            → batch import of local files, dry-run + idempotent (note.create; note.edit per entry for overwrite; session only; docs/SPEC-LIVROS-SERVIDORES.md §2.4, server/docs/IMPORT.md)
GET    /api/info                            → {name, version, protocol, public_key, registration, max_file_mb, folder_rename_links?, sso_find?}  (public; `folder_rename_links: true`: `folders/rename` rewrites links, docs/SPEC-OPS.md §7.8; `sso_find: true`: `POST /api/auth/sso/find` answers, comes with several organizations, docs/SPEC-ENTERPRISE.md §22.11)

GET    /api/vaults/:vault/audit             → audit log     (capability: audit.read)

GET    /api/vaults/:vault/grants            → group and org grants (member)          (docs/SPEC-ENTERPRISE.md §6.1)
PUT    /api/vaults/:vault/grants            → create/change a grant (members.manage, no escalation)
DELETE /api/vaults/:vault/grants/:id        →                  (members.manage)
GET    /api/vaults/:vault/folders           → restricted folders the caller can see (§8.9)
PUT    /api/vaults/:vault/folders           → create/change a rule (folder.manage + write level on the prefix)
DELETE /api/vaults/:vault/folders/:id       →                  (folder.manage + write level on the rule's prefix; a rule the caller cannot see is 404)
POST   /api/vaults/:vault/federations/:id/resume → resume a link paused because the book changed organization (vault.federate; a followed book: its owner only; session only; §22.7; comes with several organizations)
GET    /api/org, /api/org/members, /api/org/books; PATCH /api/org/members/:user; POST /api/org/books/:vault/self-add   (org roles, §3.3, §7.3)
GET    /api/groups, /api/me/groups; POST /api/groups; GET/PATCH/DELETE /api/groups/:group; members and parent routes   (§4.4)
GET    /api/auth/sso/providers              → enabled providers, public (§9.1)
POST   /api/auth/sso/find                   → {providers: [{id, display_name}]} for {domain} or {code}, public (§22.11; comes with several organizations, 404 without them)
GET    /api/auth/sso/:id/start, /callback   → OIDC/GitHub sign-in, ends in POST /api/auth/device-links/redeem (§9.3)
POST   /api/auth/sso/link/confirm           → password-confirmed email link (§10.1)
GET    /api/users/me/identities; DELETE /api/users/me/identities/:id   (§10.2)
POST   /api/auth/device/code, /device/token (public); /device/verify, /device/approve, /device/deny (session)   (§11)
POST   /api/auth/mfa/verify, /api/auth/step-up; MFA enrolment routes   (§13)

WSS    /api/vaults/:vault/notes/:id/sync    → Yjs sync + awareness for note
WSS    /api/vaults/:vault/events            → vault-level event stream (member changes, etc.)
```

**Creating a note in a folder.** `POST /api/vaults/:vault/notes` creates at the root and takes no path. A client that creates a note, a board or a canvas in a folder MUST use the op `note.create` of `POST …/ops` (docs/SPEC-OPS.md), with the final `path`:

- For a copy or any other note whose content is already decided, it sends `rules: false`, so that the book's folder rules (docs/SPEC-TEMPLATES.md §3) change nothing.
- On `conflict` the path is taken: it tries the next name (`Plano-2.md`, `Plano-3.md`, …). On `folder_denied` it stops and says so.
- It MUST NOT fall back to `POST …/notes` and a move when the folder is restricted or it does not know whether it is: until the move, the note is at the root, open to the whole book (docs/SPEC-ENTERPRISE.md §8).

All authenticated requests use `X-Lumi-Token: <session>` header (or `Authorization: Bearer`). AI agents use `Authorization: Bearer lpk_…` plus `Lumi-Agent-Run`, and reach only the routes of `docs/SPEC-AI.md` §3.4. WebSocket upgrades require the same header during the handshake (origin allowlist enforced).

## Client surfaces

### Web client

- Login screen scoped to its origin server.
- Vault selector: list of vaults the logged-in user belongs to on this server. (Vaults from *other* servers are not visible to this web client; users access them via that server's web client or via the TUI.)
- Note browser per vault.
- Yjs-backed editor (CodeMirror 6 + `y-codemirror.next` + `@codemirror/lang-markdown`).
- Awareness/presence: live cursors with color + display name.
- Member management UI (gated on capabilities).
- Role editor (gated on `roles.manage`).
- Invite generator (gated on `members.invite`).

### TUI

- `lumi vault list` / `lumi vault create` / `lumi vault link` / `lumi vault clone`.
- Per-vault interactive view (current TUI shape, scoped to one vault at a time).
- Login flow per server (`lumi login <server-url>` interactive prompt).
- Edit flow:
  1. Open note → fetch `snapshot` (synced vault) or read file (local-only).
  2. Launch `$EDITOR`.
  3. On save: post `diff` (synced) or write file (local-only).
- Background WS subscription (synced vaults) updates the note list on remote changes; doesn't disrupt active `$EDITOR` session.

## Migration from v1

On first start of v2 server against a v1 `LUMI_ROOT`:

1. Detect v1 layout (notes at root with no `<workspace-slug>` parent, no `.lumi/vault.yaml`).
2. If non-interactive (`LUMI_ADMIN_USERNAME` + `LUMI_ADMIN_PASSWORD` set): create admin user.
3. If interactive (TTY): prompt for admin username/password.
4. Create `personal` vault with admin as sole member (Admin role).
5. Move all v1 notes into `<LUMI_ROOT>/personal/` and update their FS paths.
6. Initialise CRDT state for each note from current content.
7. Write `<LUMI_ROOT>/personal/.lumi/vault.yaml`.

Migration is idempotent (subsequent starts detect the personal vault and no-op). A `--no-migrate` flag exists to skip and treat as fresh install.

## Phased rollout

| Phase | Scope | Output |
|---|---|---|
| 0 | This spec — review and lock | `SPEC.md` (this file) |
| 1 | `lumi-server`: Postgres + migrations + Fiber + auth + users + vaults + roles + members + invites | One submodule PR |
| 2 | `lumi-server`: CRDT engine (yrs cgo), note persistence, FS watcher, Yjs WS sync, TUI snapshot/diff endpoints | One submodule PR |
| 3 | `lumi-server`: audit fixes from prior security review baked into all handlers (path traversal, atomic writes, CSP/CORS, MaxBytesReader, graceful shutdown, etc.) | One submodule PR |
| 4 | `lumi-web`: auth UI, vault selector, Yjs+CodeMirror editor with awareness, members/roles/invites UI, audit-fix items (DOMPurify, CSP, sanitisation) | One submodule PR |
| 5 | `lumi-tui`: multi-vault model, multi-server account store, login flow, vault link/clone, snapshot+diff sync, audit fixes (frontmatter writer, atomic writes, token perms) | One submodule PR |
| 6 | Docker compose update (Postgres service, env vars, healthcheck), `.env.example` refresh, README rewrite | Submodule + monorepo PRs |
| 7 | Bump submodule pointers in monorepo, update `CLAUDE.md` to describe v2 | Monorepo PR |

Each phase ends with a working build. Phase 1+2+3 must land before Phase 4 starts (web depends on server). Phase 5 (TUI) can start in parallel with Phase 4 once Phase 2's REST endpoints exist.

## Open implementation calls (resolved by default unless flagged)

- **`yrs` cgo binding** — use `github.com/y-crdt/y-crdt`'s C FFI; build via Cargo invoked from `go generate`. Docker base image: `golang:1.23-bookworm` + `rustup`. Acceptable trade-off: Rust toolchain in the build pipeline.
- **Fiber v3** over v2 — current stable, expected long-term.
- **Postgres connection** — `pgx/v5` with the standard pgxpool. No ORM; hand-written SQL with `sqlc` for type-safe codegen.
- **Password hashing** — `bcrypt` cost 12. Future migration to argon2id is straightforward (compare-by-prefix dispatch).
- **Search** — out of scope for v2.0; placeholder is a Postgres trigram index on `notes.title` + `notes.body_cache` (where `body_cache` is the latest CRDT-rendered text). Full-text search is v2.1.
- **Attachments / media** — stored under `<vault>/.lumi/attachments/<sha256>` with content-addressed filenames; metadata in `notes` table reference. Out of scope for v2.0 surface beyond what v1 already does (raw `<vault>/files/<path>` serving).
- **Audit log retention** — default 90 days; configurable via `LUMI_AUDIT_RETENTION_DAYS`.
- **Rate limiting** — token bucket per IP at `/api/auth/*` (10/min) and per-session at write endpoints (60/min). Implementation via `github.com/gofiber/contrib/limiter`.

## Testing strategy

The v1 project convention was "no automated tests" — manual only. v2 supersedes that for security-critical and CRDT paths (per Pillar 7 / QA).

Required automated coverage:

- **Unit tests** (`go test ./...`):
  - `internal/auth` — token issue/validate/expire, constant-time compare, password hashing parameters.
  - `internal/domain/capability` — wildcard matching, role evaluation, denial paths.
  - `internal/storage/fs` — `SafeJoin` rejection of `..`, absolute paths, symlink escapes; atomic write semantics.
- **Integration tests** (`go test -tags=integration` with `testcontainers-go` Postgres):
  - Register → login → access protected endpoint → logout.
  - Invite create → accept (new user signup) → vault membership with correct role.
  - Capability check at every role boundary (Admin / Editor / Viewer / Commenter for the seed roles plus a custom role).
  - CRDT round-trip: web edit → server persist → cold-start → server replay → web edit again. Assert convergence.
  - FS watcher: external file edit → diff-merge into CRDT → broadcast to subscribed clients.
  - LGPD cascades: account deletion empties sessions + sole-admin personal vault; nullifies audit log; preserves shared vault content.
  - LGPD export: zip contains manifest + all owned notes + redacted audit subset.
- **Smoke tests** — `make smoke` brings up `docker-compose` (server + postgres) and exercises register → vault create → note create → invite → accept → edit. Run pre-merge.
- **Web client** — Playwright tests for login, vault selection, edit-with-presence (two browser contexts), and invite-accept signup. Manual UI testing remains primary for visual polish and theme regressions.

Coverage targets: 80%+ for `internal/auth`, `internal/domain/capability`, `internal/storage/fs`. Lower elsewhere; integration tests cover the rest.

CI runs unit + integration on every PR. Smoke + Playwright run nightly and on release branches.

## Out of scope for v2.0

- Comments on notes (Commenter role exists but functions as Viewer until v2.1)
- Full-text search beyond title/path trigram
- Attachments UI beyond v1's raw serving
- Mobile clients
- E2E encryption (server reads plaintext; deployment trust model unchanged)
- Cross-server vault federation / migration tooling beyond manual export/import
- Single-sign-on / OIDC / SAML (superseded for OIDC and GitHub by `docs/SPEC-ENTERPRISE.md`; SAML and SCIM stay reserved, §18)
- Webhooks / API for third-party integrations
- Public read-only sharing of vaults

## Threat model summary

- Server is trusted by all members of a vault; reads plaintext notes and CRDT state.
- Each server is its own trust boundary; no cross-server identity. (Federation and org trust: `docs/SPEC-ESPELHO-SELADO.md`, `docs/SPEC-ENTERPRISE.md` §14.)
- Org and server admins manage people and books but never read content; personal books show them metadata only. Restricted folders are server-enforced access control, not secrecy from the operator (`docs/SPEC-ENTERPRISE.md` §1, §7, §8).
- Session tokens are bearer credentials; treat with same care as passwords. Always over TLS in production.
- Vault content is server-side plaintext; backup/snapshot strategy is the operator's responsibility.
- DOM XSS via user-authored markdown is mitigated client-side via DOMPurify + CSP (defence in depth); server does no markdown sanitisation.

## Glossary

- **Vault** — a directory of notes; the unit of organisation, permissioning, and sharing.
- **Server** — a `lumi-server` instance hosting one or more vaults for one or more users.
- **Account** — a user identity scoped to a single server.
- **Member** — an account with a role on a specific vault.
- **Role** — a named set of capabilities; per-vault.
- **Capability** — a permission string like `note.edit`.
- **CRDT** — Conflict-free Replicated Data Type; here, Yjs.
- **Snapshot** — compacted CRDT state for a single note.
- **Update** — incremental Yjs change record.
- **Local-only vault** — a vault not bound to any server.
- **Server-bound vault** — a vault paired with a server for collaboration.
