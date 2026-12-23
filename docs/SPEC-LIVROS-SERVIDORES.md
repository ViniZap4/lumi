# lumi books and servers: where a book lives, who reaches it

- Status: **normative** for the web, Apple and TUI clients and the server. Written 2026-12-06 from the "Livros entre local e servidor" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner.
- Extends `docs/SPEC-LIVROS.md` (account key, `books.yaml`, §5 "Ligar"), `docs/CRDT-CLIENT-PROTOCOL.md` (§12 lineage), `docs/SPEC-ESPELHO-SELADO.md` (mirrors, promotion) and `docs/SPEC-SETTINGS.md` (the Books and Accounts sections). Keys follow `docs/SPEC-KEYMAP.md`.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **One panel per book** answers "where does this book live and who reaches it", identical on web, Mac and TUI, plus one overview screen "Books and servers" (§7).
2. **Link to a server is an upload job**, not a loop of `PUT`s: a manifest, per-file state, idempotency keys, a dry-run that reports conflicts, resume after a crash, and a final report (§2).
3. **The local folder is never deleted** by any action in this spec. Linking makes it the bound copy; "take off the server" ends with it as a plain local book (§5).
4. **Nothing leaves the device without a disclosure** the first time per (book, server) (§3.4).
5. **People and access reuse the existing members, roles, invites and audit endpoints**; only a few gaps need new routes (§4).
6. **Moving a book between servers keeps CRDT histories** through the existing federation/mirror machinery and the `Trocar servidor` flow; what is lost is stated precisely (§6).

## 1. What exists today

| Piece | Where | Behaviour |
|---|---|---|
| Link to a server | `tui-client/cmd_books.go` (`lumi books link`), legacy `lumi vault link` | Binds a folder to a vault that **already exists** on the server and records `vault_id` in `books.yaml`. It does not create the vault and does not upload a folder with unknown notes. |
| Clone | `tui-client/cmd_vault_clone.go` | Downloads a vault into a folder, rejects unsafe note paths, skips existing files. |
| Unlink | `tui-client/cmd_books.go` `runBooksUnlink` | Removes the binding; the server vault stays intact. |
| Sync | `tui-client/cmd_vault_sync.go` | 3-way `/diff` against bases in `<UserCacheDir>/lumi/books/<id>.bases/`. `scanLocalNotes` keys local `.md` files by frontmatter `id` (a canvas by its book-relative path). A file with no id is counted in `SkippedNoID`; a file whose id the server does not know is counted in `PushSkippedUnknownID` and left alone ("sync does not create"), because `/diff` only patches an existing note. Attachments sync by sha256 (`PUT /files/*`). |
| Transfer, copy | `tui-client/cmd_vault_transfer.go`, `cmd_vault_copy.go` | Ownership transfer (server `POST /api/vaults/:vault/transfer-ownership`) and vault copy (`POST .../copies`, new epochs). |
| Server | `server/internal/{vaults,members,roles,invites,audit,notes,files,federation}` | `GET/POST/PATCH/DELETE /api/vaults[/:vault]`; `GET .../members`, `PATCH/DELETE .../members/:user`; `GET/POST .../roles`, `PATCH/DELETE .../roles/:role`; `GET/POST .../invites`, `DELETE .../invites/:token`; `GET .../audit` (only `limit`/`offset`); `GET/POST .../notes`, `GET/PATCH/DELETE .../notes/:id`, `/diff`, `/snapshot`, `/state-vector`, `GET .../changes`; `GET .../files`, `PUT/GET/DELETE .../files/*`; `POST .../transfer-ownership`; federation (`.../federations`, `federated-members`, `federation-invites`) and one-way mirrors (`lumi-server mirror ...`, CLI only). |

`POST .../notes` cannot serve as an import path: it takes `{title, body, tags, kind, frontmatter}` (frontmatter allow-listed to `kanban-plugin`), derives the id and path from the title slug at the book root (`allocateNoteID`) and writes its own frontmatter. It preserves neither id, folder, frontmatter bytes nor timestamps.

The gaps the backlog names are real: no client can create-and-fill a vault from a local folder, the Mac has no "link" action, and `vault sync` cannot introduce a note.

## 2. Link a local book to a server

### 2.1 Entry points

- Mac/web: book panel (§7) → **Ligar a um servidor...** (en: Link to a server...). Web has no local folder, so on web the action applies to books in the browser's "this device" store only if D8 is accepted; otherwise it is Apple/TUI only.
- TUI/CLI: `lumi books link <dir> --server <url> [--account <user>] (--create [--name <n>] | --into <vault-slug|id>) [--dry-run] [--resume] [--json] [--yes]`.
  - `--create`: new vault named `--name` (default: the folder name). `--into`: merge into an existing vault the caller can write to.
  - Without `--create`/`--into`, the legacy behaviour (bind to an existing vault, no upload) stays as today's `lumi books link [--name <n>] [--server <url>] [--account <user>] [--vault <slug|id>]` and is documented as "bind only".
  - `--yes` skips the §3.4 disclosure prompt only if the disclosure for this (book, server) was already accepted (D3).

### 2.2 Flow

1. **Choose**: account (a `server_url`+`username` pair), then *create* or *merge*. Merge lists vaults where the caller holds `note.create` and `note.edit` (seed Editor or Admin).
2. **Scan** the folder (client, no network): notes (`*.md`, `*.canvas`), attachments (everything else under the book that `PUT /files/*` accepts: extension allowlist, at most `LUMI_MAX_FILE_MB`, default 25; `GET /api/info` does not expose the limit today, so it gains `max_file_mb`, §8, and until then a `413` marks the entry `skipped`), skipping `.git`, `.obsidian`, `.trash`, `.lumi/`, dotfiles and the app's own state. Build the **manifest**.
3. **Disclose** (§3.4) and confirm.
4. **Dry-run** `POST /api/vaults/:vault/import?dry_run=1` with the manifest (§2.4). For `--create` the vault is created first (`POST /api/vaults`) only after the person confirms; a dry-run for a create targets no vault and reports only size and name conflicts.
5. **Upload** in batches (§2.3), with progress.
6. **Bind**: on success (or on the first accepted batch, so resume has a target) write `vault_id` and `server_url` into `books.yaml`, then run one `vault sync` pass to seed bases (`<id>.bases/`) so the next sync is a 3-way, never a blind overwrite.
7. **Report** (§2.6).

### 2.3 Manifest, per-file state, resume

The client keeps the job file at `<UserCacheDir>/lumi/books/<book-id>.link.json` by default, or, when the person picks the per-book option, inside the book as `.lumi/link.json` (portable; owner decision 2). Either way it is 0600 and holds no secrets:

```json
{"v":1,"job":"01J...","server":"https://...","vault":"<id|null>","mode":"create|merge",
 "files":[{"path":"a/b.md","kind":"note|canvas|file","sha256":"...","size":123,
           "note_id":"ulid-or-frontmatter-id","key":"01J...","state":"pending|sent|exists|conflict|skipped|failed",
           "err":null}]}
```

- `key` is a ULID minted once per file and reused by every retry (same pattern as `ops-wire.ts`). It is the idempotency key sent to the server (§2.4).
- State is written after every batch response, atomically (write temp, rename). A crash leaves at most one batch in `pending`; resuming resends it and the server answers `exists` for what already landed.
- `--resume` (and the Mac/web "Retomar" button) re-reads the job file; if the folder changed since (size or sha256 differs for a `sent` entry), that entry returns to `pending` and goes through the merge rules of §2.5 as an edit.
- Batches: up to 100 notes or 8 MiB, one attachment per request through the existing `PUT /files/*`. Concurrency 4. Backoff on `429`/`5xx` honours `Retry-After`.

### 2.4 New server endpoint: batch import

`POST /api/vaults/:vault/import` (one new route; everything else reuses what exists).

- Auth/capabilities (`domain/capability.go`): `note.create` on the route; `note.edit` checked per entry for `overwrite` (an entry that needs it without it returns `skipped`, reason `forbidden`). There is no file capability: attachments keep using `PUT /files/*`, which already requires `note.create` for a new path and `note.edit` to replace one. Session-only: agent tokens (`lpk_`) are refused (default-deny allowlist, SPEC-AI).
- Request: `{"job":"<ulid>","dry_run":false,"on_conflict":"keep_both|skip|overwrite","notes":[{"key","path","content","mtime?"}]}`. `content` is the file text verbatim, frontmatter included (the on-disk format is preserved, CLAUDE.md "Note Format"). Max 100 notes or 8 MiB per request.
- Response (200, per entry, in request order): `{"key","note_id","status":"created|exists|conflict|skipped|invalid","epoch","conflict":{"kind":"id|path","other_note_id","other_path"}|null,"error":"..."}` plus `{"vault_head":N}`.
- Semantics:
  - **Idempotent per entry on `(user, key)`**, reusing `op_requests` (migration 0013; owner decision 9, no migration). That table has no action-kind column: the row's `idempotency_key` is `import:<key>`, `request_sha256` is the sha256 of `vault|path|content|on_conflict`, `response` holds the entry result and `note_ids` the note, with the existing `OpRequestTTL` expiry (24 h). A replay returns the stored entry with `status:"exists"`; the same key with a different hash or vault returns `invalid` with `error:"idempotency_mismatch"` (the ops executor's code). After expiry a replay still lands on `exists` through the content comparison, so a resume after 24 h is safe.
  - **New service path**, not `POST .../notes` (§1): the server writes `content` byte for byte at `path` (validated by `domain.ValidateNotePath`; folders created) and inserts the note row. The id follows the rule the server applies to a file it finds on disk (fswatch/init): frontmatter `id` when present, else the path-derived id; a new `.canvas` gets an opaque id, except at the root, where it may have its exact file name; never an id with a `/` (from the next server on; CRDT-CLIENT-PROTOCOL §13). Timestamps live in the frontmatter and are kept as sent; the row's `created_at`/`updated_at` come from them, else from `mtime`, else now, with future values clamped to now. The server never adds frontmatter, except an `id` in the cases of SPEC.md NF13 (the file's text has to change anyway, or the note goes into a restricted folder).
  - **Conflict kinds**: `id` (a note with the same `id` exists with different content) and `path` (a different note holds that path; the only kind for a canvas, which its path alone identifies, from the next server on). `exists` means identical content (sha256 of the normalised text equal). `on_conflict=keep_both` creates `<stem> (importado).md` at a free path with a fresh id; `skip` leaves the server note; `overwrite` replaces its text as an edit (§2.7). `dry_run` never writes and never consumes keys; it returns the same per-entry statuses it would produce.
  - An old copy of a note that went into a restricted folder is `skipped` with `error:"id_retired"`, whatever `on_conflict` says (SPEC-ENTERPRISE §8.7; not in the server yet).
  - `skipped` with `error:"unavailable"` (from the next server on): the book's other creates did not finish in time, or the note to overwrite moved meanwhile. Nothing of that entry was written; the client sends it again, with the same key. In the first case the rest of the batch is skipped the same way; the entries before it stand.
  - Each created note is a new CRDT history (§2.7). The batch feeds the same side effects as a create: agenda index, one SSE `vault.head`, and one audit entry `import.batch` (new action; counts only, never content or paths).
  - Invalid paths (traversal, reserved names, over-long) return `invalid` for that entry, never fail the batch.
- Errors: `403` missing capability, `403 mirror_read_only` on mirror books (capguard's existing denial), `413` batch too large, `429` rate limit.

Attachments reuse `PUT /api/vaults/:vault/files/*`: the client skips an entry whose sha256 equals the server's (`GET .../files` list or the `ETag`, which is the sha256), sends `If-None-Match: *` for a new path (`412` means another device created it first: compare and treat as a conflict), and gets `413` over `LUMI_MAX_FILE_MB` and `415` off the allowlist (both `skipped`, never retried).

### 2.5 Create vs merge

- **Create**: the vault is empty, so no conflicts; the job is a pure upload.
- **Merge** into an existing vault: the dry-run lists conflicts. Default policy `keep_both` (no data loss on either side; consistent with the "(conflito offline)" rule of CRDT §12). The client shows the conflict list (path, which side is newer, sizes) and lets the person choose per conflict: keep both, keep local (`overwrite`), keep server, or skip, with "apply to all remaining" (owner decision 1). Merge never deletes a server note.
- **After `keep_both`** the server holds its own note at the original path and the local text as a new note at `<stem> (importado).md`. The client mirrors that on disk: the local file moves (never deleted) to the `(importado)` path with that note's id, and the server's original is pulled into the freed path, both recorded as synced, so the first sync neither conflicts nor writes a `.conflict-` copy.
- Notes whose frontmatter `id` is missing: the client asks once per job (default yes, D6) to write the id the server derives into the local file; otherwise the file is left untouched and the client records the path→id mapping in the base store, so sync keys that file by path.

### 2.6 Progress and final report

Progress: `n/N notes, m/M attachments, bytes`, per-file state in the job file, and a cancel that leaves the job resumable. The report (screen and `--json`) lists counts per status, every `conflict`/`invalid`/`failed` entry with path and reason, bytes sent, elapsed time and the resulting `vault_id` and epoch range. The report is stored with the job file and offered as a copyable block. A job with failures leaves the book bound but flagged "Subida incompleta" (status line of SPEC-LIVROS §4) until `--resume` finishes or the person dismisses it.

### 2.7 Epoch rules

- A note created by import starts a **new CRDT history**: the server stamps a fresh `crdt_epoch` on the row (CRDT §12: create) and the Yjs doc is later built from the file (`lumi:init-from-file`). No client holds a replica of it, so there is nothing to invalidate.
- `overwrite` of an existing note is an edit, not a new history: the epoch is unchanged and the text is applied as minimal ranged ops through the same diff-merge fswatch uses for external edits (never replace-all), so live editors keep their sessions.
- Importing never deletes and recreates a note, so no existing epoch changes. A device holding an older clone of the same vault keeps its lineage and syncs normally. The report warns when it detects a second `books.yaml` entry for the same folder on this device.
- A re-run of the same job never changes epochs (idempotency). A *new* job over the same folder and vault yields `exists` for identical notes, so epochs are stable.

### 2.8 `vault sync` after linking

`vault sync` gains a **create path** when the book is linked and the setting of §3.3 allows it: files counted today in `PushSkippedUnknownID` (id unknown to the server) and `SkippedNoID` (no id; the server derives one) are sent through `POST .../import` (batched, `on_conflict=keep_both`) instead of being skipped. With the setting "ask" they are listed as "N novas notas aguardando envio". Both counters stay for files the person chose to ignore.

## 3. Automatic or asking

### 3.1 Settings

SPEC-SETTINGS ids are `[a-z0-9.-]` (no underscores), and `books.*` ids are book scope, stored in `vaults.book_settings` and writable only with `vault.manage` (SPEC-SETTINGS §3.1, §4). A local-only book has no server row, and placement is a statement about one folder on one device, so only the account policy is a registry row:

| Where | Key | Values | Default |
|---|---|---|---|
| registry, section `accounts`, scopes `[account]` | `accounts.new-books` | `ask` / `auto` / `local` | `ask` |
| `books.yaml` entry (per device) | `placement` | `local` ("Sempre local") / `sync` ("Sincronizar com...") / absent | absent |
| `books.yaml` entry (per device) | `external_new_files` | `send` / `ask` | `send` |

The account row travels with the account (SPEC-SETTINGS §4.1), so it follows a person across devices; `auto` targets that account's own server. The two `books.yaml` fields are written byte-identically by Apple and TUI (SPEC-LIVROS §2.3) and are shown in the Books section next to the book.

### 3.2 New local books

When a book is created locally (new folder, `lumi books new`, "Ligar pasta..."), `accounts.new-books` decides: `ask` shows the choice sheet (Keep local / Upload to <server>), `auto` starts §2 in create mode with the disclosure already accepted for that account (§3.4), `local` does nothing. With several accounts, `auto` applies to the account marked default; if none is, it degrades to `ask`. Per-book `local` always wins over the account policy.

### 3.3 External new files in a linked folder

New `.md`/`.canvas`/attachment files appearing in a linked folder (editor, Finder, git pull) are picked up by the existing file watchers/sync. `external_new_files: send` (default) uploads them on the next sync pass through `POST .../import`; `ask` batches them in the status line ("3 novas notas fora do app") with Send / Ignore / Always ignore this path. Ignored paths are stored in the `books.yaml` entry. Files over the server size limit, or in paths the server refuses, are reported, never retried in a loop.

### 3.4 First-upload disclosure (LGPD)

Before the first upload of a (book, server) pair, and again when the manifest grows past the last accepted one by more than 20 percent or a new top-level folder, the client MUST show:

- the destination: server name, URL, account, and "everyone with access, now and later, can read these notes" with the current member list when merging;
- counts and sizes: notes, canvases, attachments, total bytes, the largest 5 files;
- what is sent: file contents, frontmatter (including any personal data in it), paths, timestamps; what is not: the rest of the disk, tokens, settings, `.obsidian`, hidden files;
- sensitive hints (non-blocking): files whose names or frontmatter match `senha|password|token|cpf|chave`, shown as a checklist the person can exclude;
- a link to the server's retention/erasure terms if `GET /api/info` publishes one.

Acceptance is stored in `books.yaml` as `disclosure: {server, at, files, bytes}` (no content). The server never sees the disclosure; the audit records `import.batch` with counts.

## 4. People and access, from the apps

The panel's "Pessoas" tab uses what exists. Capabilities are the vault's; every control is disabled with an explanation without the capability.

| Need | Endpoint (exists) | Capability |
|---|---|---|
| List members, role, since | `GET /api/vaults/:vault/members` (+ `GET .../federated-members`) | any member (no capability guard) |
| Change role / remove | `PATCH`, `DELETE .../members/:user` | `members.manage` |
| Roles, incl. custom | `GET .../roles` (any member); `POST .../roles`, `PATCH/DELETE .../roles/:role` | `roles.manage` |
| Invites (links) | `GET/POST .../invites`, `DELETE .../invites/:token` | `members.invite` |
| Access history | `GET /api/vaults/:vault/audit` | `audit.read` |
| Transfer ownership | `POST .../transfer-ownership` | owner only (checked in the service) |

Names are the constants in `server/internal/domain/capability.go`. Seed roles: Admin `*`; Editor `note.read/create/edit/delete/move/comment`; Viewer `note.read`; Commenter `note.read/comment`. With an organization, access also comes from group and org grants and is clamped by ceilings (`docs/SPEC-ENTERPRISE.md` §6); grants are listed with `GET /api/vaults/:vault/grants` (any member) and changed with `PUT`/`DELETE` (`members.manage`).

UI contract: members sorted by role then name, each row with role chip, "desde <date>" (`joined_at`), and for federated members the home server. Role change is an inline select; remove has an inline confirm. The audit tab filters by actor, action class (access, content, settings, federation) and range, and never shows note content.

**Gaps (to be built, in order of value):**
1. `invited_by` in the members payload (`joined_at` already exists).
2. Audit filters (`actor`, `action`, `since`, `until`, cursor) on `GET .../audit`, which today takes only `limit`/`offset`.
3. Invite to a *user* (not a link), accepted as D5: `POST .../invites {"user":"<username>"}` (today the body is `{role_id, max_uses, expires_at, email_hint}`, links only) creates a pending invite delivered through the SSE feed as `vault.access`; membership starts only when the invitee accepts.
4. Per-folder access: **superseded** by `docs/SPEC-ENTERPRISE.md` §8 (2026-12-14, owner decision O3). Restricted folders are an allow-list enforced by the server on every surface; hidden notes are absent, never `403`. The panel's "acesso é por livro" line goes away once wave E5 ships; until then it stays.
5. A "who can see this book" summary (counts by role, pending invites, federation peers) in one call for the overview screen; clients may compose it from existing calls first.
6. **Groups in "Pessoas"** (`docs/SPEC-ENTERPRISE.md` §6, wave E8): with an organization the tab lists direct members **and** grants (`GET .../grants`): a group row shows the group, its role and "via grupo <nome>", an org grant shows "Toda a organização" (guests excluded). Grant changes need `members.manage` and follow the no-escalation rule; each member row shows its access chip (`access.level`, `access.via`, the read-only seal). Restricted folders appear under the book's folder properties, never in Pessoas.

## 5. Taking a book off the server

| Action | Effect | Guard |
|---|---|---|
| **Desligar** (exists) | Binding removed; the server vault is untouched; the folder becomes a local book. | none beyond a confirm |
| **Tirar do servidor e manter local** | Verified full download, then deletion of the server vault. | `vault.manage` (the `DELETE /api/vaults/:vault` guard); clients offer it to the owner only; double confirm |
| **Transferir a posse** | Ownership moves to any member; the service promotes them to Admin if needed; the former owner keeps their role. | owner |

"Remove from server, keep local", in order:

1. **Preflight**: refuse while a federation or mirror is active (list them; the owner must sever or promote first, §6) and while the book has unresolved sync conflicts.
2. **Full download** into the bound folder (a normal `vault sync` plus attachments), then **verify**: every note in `GET .../notes` present locally by id and path with equal normalised sha256, and every entry of `GET .../files` present with equal sha256. Verification failure aborts with a list; nothing is deleted.
3. **Optional export** (zip) offered, always, because the deletion is irreversible.
4. **Members' outcome** (owner decision 4), chosen for all members at once or per member:
   - access: `none` (deleted with the book), `read_only_until` (the book stays on this server, read-only for everyone, until a date the owner sets), or `moved` (the owner first moves the book to another server, §6.3, and grants them there);
   - delivery: `none`, `export` (their client offers an export before wiping), or `local_copy` (where their client has a folder for the book, it writes the book there as a plain local book).
5. **Double confirm**: first the summary (each member's outcome, notes and attachments to be erased on the server), then typing the book name.
6. **Delete.** If any member has `read_only_until` or `local_copy`, the server first puts the vault in a **removal window** (new): every write is refused like a mirror's (`403 mirror_read_only`, WS `4403`), `GET /api/vaults/:vault` gains `removal: {delete_after, access, delivery}` (the caller's own outcome) and `vault.updated` fires so clients act (download for `local_copy`). The window lasts until the latest `read_only_until`, or 7 days when only `local_copy` was chosen. Then the existing vault delete runs, emitting `vault.revoked` with the existing `reason: "deleted"` and a new field `removal: {access, delivery}` per member, and the audit entry `vault.delete`. A member offline at that moment learns the outcome on reconnect from a small `vault_removals` tombstone (vault id, user id, outcome; no content), kept 30 days.
7. **Client behaviour** on `vault.revoked` with `removal`: replicas are always wiped (LGPD, CLAUDE.md "Offline"); before the wipe the client offers an export when `delivery` is `export`, writes the local copy when `local_copy`, and does neither when the owner chose `none` (the owner's decision overrides the default export offer). Without `removal` (older servers, other reasons) the existing rule applies: offer an export, then wipe. Members get a notice "O dono tirou <livro> do servidor".
8. **Rebind**: the owner's `books.yaml` entry loses `vault_id`; the folder stays a local book.

Ownership transfer: the panel's "Transferir a posse..." lists every member, says that a non-Admin becomes Admin, needs a typed confirmation and calls `POST .../transfer-ownership`, which audits `vault.transfer` and emits `vault.updated`. Leaving a book you own without transferring is refused with a pointer to transfer or remove.

Data erasure on the server follows LGPD: deletion removes notes, Yjs updates, snapshots, files and FS mirror; backups age out under the server's retention (declared in `GET /api/info`, D10).

## 6. More than one server

### 6.1 Model

A book has exactly one **home** server (SPEC-LIVROS: a bound book syncs with a single server). Other servers hold it in one of two relations, both existing:

- **Federation** (`/vaults/:vault/federations`): the other server is a full replica with its own members; edits flow both ways; the home enforces a capability ceiling per link.
- **One-way mirror** (SPEC-ESPELHO-SELADO A1-A13): a read-only copy for backup, reading elsewhere or publishing; home only sends.

The panel shows both under "Servidores" and offers **Adicionar espelho...** / **Federar...** wizards that call the existing admin/user flows (A13 user API, federation invites). A client binds to one home; it never writes to a mirror (the server answers WS `4403 read_only` / REST `403 mirror_read_only`).

### 6.2 Per-book server view

For each server relation: URL, relation (home / federated / mirror / published), link health from the A13 federation fields (`status`, `paused`, `lag_seq`, `erasure_lagging`; mirror side `home_seq`, `promoted`, `last_integrity_at`), `last_contact_at` as **last push**, notes behind, and actions (pause, resume, resync, remove, promote). Data comes from the existing federation/mirror status endpoints; a single `GET /api/vaults/:vault/servers` aggregate is a convenience, not a requirement (§8).

### 6.3 Changing the home ("migrate")

Two supported paths; both preserve CRDT histories because they keep the same vault UUID and note epochs.

**Planned migration (both servers up).** Add the target as a one-way mirror (full backfill, epochs adopted, A7), wait until `lag_seq == 0` and the integrity pass is clean, make the source read-only (the §5 removal-window read-only state, which is new; no vault-level freeze exists today), run `mirror promote <vault> --confirm` on the target (CLI only, as today), then on the old server turn the book into a mirror of the new home (it joins as a mirror per A12 "Re-linking is a new federation"). Clients use "Trocar servidor" (SPEC-LIVROS §2.4), keeping their Y.Docs and replicas.

**Disaster migration (old home gone).** `mirror promote` on the surviving mirror; same result minus whatever the mirror had not yet received.

What is **kept**: vault UUID, note ids, CRDT histories and `crdt_epoch` values, files, role definitions (as local `vault_roles`).
What is **lost or changes**, stated precisely:
- members are carried over only when their key is `<username>@<new server>` and that user exists there (A12); everyone else, which on a mirror of another home is usually most members, is listed as "not carried over" and must be re-invited on the new server;
- sessions, `lpk_`/`lpc_` tokens, pending invites, publish settings, AI consents and confirmations, changesets (headless "Desfazer" and revert) and the old home's other federation links are server-local and do not move;
- audit history stays on the old server (the new home starts a new audit stream with a `mirror.promote` entry);
- anything the mirror had not received at promotion time (visible as `lagging > 0` before the freeze);
- clients that were on the old home and made edits after the freeze merge them on reconnect through the CRDT; the lineage is unchanged so no "(conflito offline)" copy is made.

The UI never offers "migrate" while the mirror is lagging or its integrity pass has open drift, and it shows the list above before the final confirm. Promote stays a CLI/admin action in this spec (D7 asks whether to add a guided desktop flow that prints the exact commands).

### 6.4 Two homes at once

Not supported. Two servers accepting writes for the same book is federation, with one home by definition. Re-linking a promoted and a revived old home is a new federation (A12) and is never automatic.

## 7. "Books and servers" overview and per-book menu

One screen on every client, named **Livros e servidores** / **Books and servers**. It is the evolution of "Gerenciar livros..." (SPEC-LIVROS §5), not a second place.

- Rows: one per book. Columns: name, where (`local`, `<server A>`, `<A> + mirror <B>`, ...), access (member count, your role), state (7-state dot), last sync/push.
- Grouping: by server, local first. Filter with `/`. Section for "Livros que aguardam subida" (policy `ask`, §3.2) and "Subida incompleta" (§2.6).
- Per-book action menu (same entries everywhere, disabled with a reason when not allowed): Abrir, Ligar a um servidor..., Pessoas e acesso..., Servidores..., Sincronizar agora, Sempre local / Sincronizar com..., Desligar, Tirar do servidor e manter local..., Transferir a posse..., Renomear, Remover da lista.
- Web: a view reached from Início's row menu and the palette (the book chip's switcher was removed by LUMI-144, 2026-12-10). Mac: a window/sheet plus the existing `CommandMenu("Livro")`. TUI: `lumi books` full-screen table and the same menu in the `lumi vault manage` view.

**Keys.** Follow SPEC-KEYMAP: `Space s` is "sync and share (opens `gs`)", and `gs` is web/Mac only ("sync details + agent activity"; the TUI has none). On web and Mac the overview becomes the *landing page of `gs`*, with sync details and agent activity as its tabs, so no new leader is allocated; the TUI reaches it through `lumi books` and `:livros`. Inside the screen: `j/k` move, `/` filter, `Enter` open, `.` or `m` open the action menu, `p` People, `s` Servers, `u` Link (upload), `x` take off server (typed confirm, never a single key), `Esc` close. Palette entries and `:` commands: `:livros` (alias `:books`) opens the screen, `:ligar` runs §2 for the current book. A key change updates `docs/SPEC-KEYMAP.md` and `spec/vectors/keymap` together; the screen is a new keymap context, so `p`, `s`, `u`, `m`, `x` there do not clash with global keys; the change to the `gs` row lands in SPEC-KEYMAP with this wave.

All screens are fully keyboard-operable and have mouse equivalents; motion follows DESIGN-LANGUAGE and turns off under Reduce Motion.

## 8. Server surface summary

| Route | New? | Purpose |
|---|---|---|
| `POST /api/vaults/:vault/import` | **new** | batch import with dry-run, idempotent, conflicts (§2.4) |
| `GET /api/vaults/:vault/audit` filters, `invited_by` in members | extend | §4 gaps 1-2 |
| `POST /api/vaults/:vault/invites {"user"}` | new | §4 gap 3 |
| `GET /api/info` `max_file_mb`, retention text | extend | §2.2, §3.4 |
| Removal window: vault read-only state, `removal` on `GET /api/vaults/:vault`, `vault_removals` tombstone | **new** (migration) | §5, also the §6.3 freeze |
| `GET /api/vaults/:vault/servers` | optional | aggregate home + federations + mirrors + last push (§6.2) |
| Feed `vault.revoked` (existing `reason:"deleted"`) gains `removal:{access,delivery}` | extend | §5 |

Everything else (notes, files, members, roles, link invites, transfer, federation, mirrors, delete, changes) exists. Idempotency reuses `op_requests` (no migration).

## 9. Security, LGPD and failure modes

- **Authorization**: every route checks per-vault capabilities; import never exceeds the caller's role; agent tokens are excluded; mirror books reject import.
- **Data minimisation**: the manifest and job file hold paths, hashes and keys, no content and no secrets; reports never include note text; audit stores counts.
- **Consent**: §3.4 is mandatory and per (book, server); `auto` policies record the consent once at policy-set time with the same disclosure text for the account, and the first actual upload still lists counts.
- **Path safety**: the server validates every import path with `domain.ValidateNotePath`; clients apply the same rules as `cmd_vault_clone.go` when scanning.
- **Erasure**: §5 removes server data; mirrors and published copies are erased through the A8 erasure pipeline within `LUMI_MIRROR_ERASURE_SLA`.
- **Rate limits**: import is rate-limited per user and per vault; large jobs slow down rather than fail.

| Failure | Behaviour |
|---|---|
| Network drops mid-upload | job stays resumable; replay is idempotent |
| Session expires | job pauses with "Precisa entrar"; resumes after sign-in, same keys |
| Server restarts between batches | per-key replay returns `exists` |
| Disk full or file vanished locally | entry `failed`, rest continues; report lists it |
| Folder edited during upload | changed entries return to `pending` on resume (§2.3) |
| Server limit exceeded (size/count) | entry `skipped` with reason, never retried automatically |
| Two devices upload the same folder | second gets `exists`/`conflict`, `keep_both` for differing content |
| Download verify fails on removal | nothing deleted (§5 step 2) |
| Member offline during removal | on reconnect the `vault_removals` tombstone gives the owner's outcome; replicas wipe after the chosen delivery |
| Mirror lagging at migration | UI blocks the final step |

## 10. Rollout waves

- **L0 (server)**: `POST .../import` with dry-run, idempotency, conflicts, audit; `/api/info` `max_file_mb`; members/audit extensions; vectors (§11).
- **L1 (TUI)**: `lumi books link --create/--into`, job file, resume, report, `vault sync` create path; disclosure prompt.
- **L2 (Apple, web)**: link action, progress and report, "Pessoas" tab on existing endpoints, overview screen (shared state reducer reused).
- **L3**: policies and settings (§3), external-file handling, "Sempre local".
- **L4**: removal window + `vault.revoked` `removal` field (server), take-off flow (verify, members' outcome, double confirm, feed notice), ownership transfer UI.
- **L5**: servers tab, mirror/federation wizards, migration guide and checks.

Each wave ends with the three clients at parity; waves L0-L2 are the minimum to close the backlog's first bullet.

## 11. Conformance and tests

Vectors in `lumi-spec` under `vectors/books-servers/`:
- `import.*.json`: request/response pairs for create, exists, id conflict, path conflict, invalid path, over-size, future timestamp clamp, frontmatter byte-preservation, `.canvas`, idempotent replay, dry-run equals real run statuses.
- `manifest.*.json`: scan rules (ignored paths, size limits, id assignment) so web, Apple and TUI build identical manifests for the same folder fixture.
- `link-job.*.json`: crash points (after batch k) and resume results.
- `removal-verify.*.json`: verify passes/fails.

Server tests: capability matrix (Viewer, Commenter, Editor, Admin, agent token, mirror book), epoch stamping on imported notes, one `vault.head` and one audit row per batch, concurrent identical jobs. Client tests: job-file atomicity, resume after kill, disclosure gating (no network before acceptance), `books.yaml` byte-identity between Apple and TUI with the new `placement`/`disclosure` fields, `vault sync` create path. Integration: the two-server testcontainers suite gains migrate-via-mirror-promote with epoch equality asserted.

## 12. Owner decisions

Decided 2026-12-06. These decisions are normative and win over any earlier section that says otherwise.

- **1. Conflicts on merge: both.** The default is `keep_both`. The client also lists each conflict and lets the person resolve it one by one: keep both, keep local, keep server, or skip. There is an "apply to all remaining" shortcut. A job run without a person (CLI `--yes`, `auto`) uses `keep_both`.
- **2. Job file location: the person chooses.** The default is `<UserCacheDir>/lumi/books/<id>.link.json`. A per-book option puts it inside the book folder as `.lumi/link.json` (portable). The job file never holds secrets in either place.
- **3.** As recommended: `auto` may skip the per-upload disclosure after one explicit acceptance per account and server. Counts are still shown, and the 20 percent growth rule prompts again.
- **4. Taking a book off the server: the owner decides what members get.** The confirm dialog asks the owner, for all members at once or per member:
  - whether they keep access, for example by moving the book to another server or keeping a read-only copy on this server for a set time instead of deleting at once;
  - what they receive: nothing, an export offer, or an automatic local copy where their client has a folder.

  The feed event (`vault.revoked` with `reason`) carries the owner's choice for that member, and each client acts on it.
- **5–11.** As recommended below.


1. **Conflict default on merge.** Options: `keep_both` (recommended: no data loss), `skip`, ask every time.
2. **Where does the job file live.** Options: `<UserCacheDir>/lumi/books/<id>.link.json` (recommended: no secrets, rebuildable), inside the book folder (portable, but pollutes a plain folder).
3. **Can `auto` skip the per-upload disclosure.** Recommended: yes after one explicit acceptance per account and server, with counts still shown and the 20 percent growth rule re-prompting; alternative: always prompt.
4. **After "take off the server", do members keep a local copy.** Recommended: offer export only (no automatic local book), because their folder may not exist; alternative: convert each member's app copy to a local book where one exists.
5. **Invite to a user (not link).** Recommended: add it, delivered over the SSE feed; alternative: links only.
6. **Write back missing `id`s into local files.** Recommended: ask once per job and default to yes for linked books; alternative: never touch the files and key by path.
7. **Guided migration UI.** Recommended: keep `promote` CLI-only and have the app show the exact commands and the checklist of §6.3; alternative: an admin-token-backed in-app button.
8. **Web local books.** Recommended: no "link" for browser-only books in this phase (web has no folder); allow only creating directly on a server. Alternative: a browser "this device" store with upload.
9. **Idempotency storage.** Recommended: reuse `op_requests` with a new action kind; alternative: a dedicated `import_requests` migration.
10. **Retention statement.** Recommended: `GET /api/info` exposes backup retention text shown in the disclosure; alternative: static client copy.
11. **Overview entry point.** Recommended: landing page of `Space s`/`gs` plus `:livros`; alternative: a new `Space b` leader.
