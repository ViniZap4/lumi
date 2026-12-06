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
| Sync | `tui-client/cmd_vault_sync.go` | 3-way `/diff` against bases in `<UserCacheDir>/lumi/books/<id>.bases/`. `scanLocalNotes` keys local files by frontmatter `id`; a file whose id the server does not know is counted in `skipped` ("SkippedNoID") and left alone, because `/diff` can only patch an existing note and sync was never given a create path. Attachments sync by sha256 (`PUT /files/*`). |
| Transfer, copy | `tui-client/cmd_vault_transfer.go`, `cmd_vault_copy.go` | Ownership transfer (server `POST /api/vaults/:vault/transfer-ownership`) and vault copy (new epochs). |
| Server | `server/internal/{vaults,members,roles,invites,audit,notes,federation}` | `GET/POST/PATCH/DELETE /api/vaults/:vault/members[/:user]`, `.../roles[/:role]`, `.../invites[/:token]`, `GET .../audit`, `POST .../notes`, `PUT/GET/DELETE .../files/*`, `POST .../transfer-ownership`, federation (`/vaults/:vault/federations`, `federated-members`, `federation-invites`) and one-way mirrors (`lumi-server mirror ...`, CLI only). |

The gaps the backlog names are real: no client can create-and-fill a vault from a local folder, the Mac has no "link" action, and `vault sync` cannot introduce a note.

## 2. Link a local book to a server

### 2.1 Entry points

- Mac/web: book panel (§7) → **Ligar a um servidor...** (en: Link to a server...). Web has no local folder, so on web the action applies to books in the browser's "this device" store only if D8 is accepted; otherwise it is Apple/TUI only.
- TUI/CLI: `lumi books link <dir> --server <url> [--account <user>] (--create [--name <n>] | --into <vault-slug|id>) [--dry-run] [--resume] [--json] [--yes]`.
  - `--create`: new vault named `--name` (default: the folder name). `--into`: merge into an existing vault the caller can write to.
  - Without `--create`/`--into`, the legacy behaviour (bind to an existing vault, no upload) stays under `lumi books link <dir> --server <url> --slug <s>` and is documented as "bind only".
  - `--yes` skips the §3.4 disclosure prompt only if the disclosure for this (book, server) was already accepted (D3).

### 2.2 Flow

1. **Choose**: account (a `server_url`+`username` pair), then *create* or *merge*. Merge lists vaults where the caller holds `note.create` and `note.write` (Editor or better).
2. **Scan** the folder (client, no network): notes (`*.md`, `*.canvas`), attachments (everything else under the book that `PUT /files/*` accepts, honouring `LUMI_MAX_FILE_MB` from `GET /api/info`), skipping `.git`, `.obsidian`, `.trash`, dotfiles and the app's own state. Build the **manifest**.
3. **Disclose** (§3.4) and confirm.
4. **Dry-run** `POST /api/vaults/:vault/import?dry_run=1` with the manifest (§2.4). For `--create` the vault is created first (`POST /api/vaults`) only after the person confirms; a dry-run for a create targets no vault and reports only size and name conflicts.
5. **Upload** in batches (§2.3), with progress.
6. **Bind**: on success (or on the first accepted batch, so resume has a target) write `vault_id` and `server_url` into `books.yaml`, then run one `vault sync` pass to seed bases (`<id>.bases/`) so the next sync is a 3-way, never a blind overwrite.
7. **Report** (§2.6).

### 2.3 Manifest, per-file state, resume

The client keeps `<UserCacheDir>/lumi/books/<book-id>.link.json` (0600, no secrets):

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

- Auth/capabilities: `note.create` always, plus `note.write` when any entry targets an existing note, plus `file.write` is not needed here because attachments keep using `PUT /files/*`. A caller with only `note.create` can import only new notes. Agent tokens (`lpk_`) are not allowed (default-deny allowlist, SPEC-AI).
- Request: `{"job":"<ulid>","dry_run":false,"on_conflict":"keep_both|skip|overwrite","notes":[{"key","path","id?","content","created_at?","updated_at?"}]}`. `content` is the file text verbatim, frontmatter included (the on-disk format is preserved, CLAUDE.md "Note Format"). Max 100 notes or 8 MiB per request.
- Response (200, per entry, in request order): `{"key","note_id","status":"created|exists|conflict|skipped|invalid","epoch","conflict":{"kind":"id|path","other_note_id","other_path"}|null,"error":"..."}` plus `{"vault_head":N}`.
- Semantics:
  - **Idempotent on `(user, job, key)`**: replaying a key returns the stored result with `exists` and creates nothing (same table pattern as `op_requests`, migration 0013, so no new table is required if it is reused with a `import` action kind; otherwise a migration, D9).
  - **Preserves** frontmatter exactly, `created_at`/`updated_at` from the request when present (the body wins over the file mtime; the server clamps future dates to now) and the folder path. A `.canvas` is a note with the `.canvas` path suffix and the id rule of CRDT protocol §13.
  - **Conflict kinds**: `id` (a note with the same `id` exists with different content) and `path` (a different note holds that path). `exists` means identical content (sha256 of the normalised text equal). `on_conflict=keep_both` creates `<title> (importado)` at a free path with a fresh id; `skip` leaves the server note; `overwrite` replaces it, requires `note.write`, and goes through the normal write path so history/changesets record it. `dry_run` never writes and never consumes keys; it returns the same per-entry statuses it would produce.
  - Each created note is **initialised from file**, which is a new CRDT history (§2.7). It is written through the same path as `POST .../notes` so the FS mirror, the agenda index, the SSE `vault.head` event and the audit entry (`import.batch`, count only, never content) all fire once per batch.
  - Invalid paths (traversal, reserved names, over-long) return `invalid` for that entry, never fail the batch.
- Errors: `403` missing capability, `413` batch too large, `409 vault_read_only` on mirror books (a mirror is read-only; importing into one is refused), `429` rate limit.

Attachments reuse `PUT /api/vaults/:vault/files/*` with `If-None-Match`-style skip by sha256 as `vault sync` already does.

### 2.5 Create vs merge

- **Create**: the vault is empty, so no conflicts; the job is a pure upload.
- **Merge** into an existing vault: the dry-run lists conflicts. Default policy `keep_both` (no data loss on either side; consistent with the "(conflito offline)" rule of CRDT §12). The client shows the conflict list (path, which side is newer, sizes) and lets the person choose per conflict: keep both, keep server, keep local. Merge never deletes a server note.
- Notes whose frontmatter `id` is missing get one assigned **by the client before upload** and written back to the local file only if the person agreed ("preserve on-disk format unless asked", D6); otherwise the server assigns the id and the client records the mapping in the base store, so sync keys by path until an id appears.

### 2.6 Progress and final report

Progress: `n/N notes, m/M attachments, bytes`, per-file state in the job file, and a cancel that leaves the job resumable. The report (screen and `--json`) lists counts per status, every `conflict`/`invalid`/`failed` entry with path and reason, bytes sent, elapsed time and the resulting `vault_id` and epoch range. The report is stored with the job file and offered as a copyable block. A job with failures leaves the book bound but flagged "Subida incompleta" (status line of SPEC-LIVROS §4) until `--resume` finishes or the person dismisses it.

### 2.7 Epoch rules

- A note created by import starts a **new CRDT history**: the server stamps a new `crdt_epoch` at creation (CRDT §12: create, init from file). No client holds a replica of it, so there is nothing to invalidate.
- Merging into an existing note with `overwrite` is an edit, not a new history: the epoch is unchanged and the replacement is applied as minimal ranged ops by the server-side differ (never replace-all, CRDT rule 3).
- Other devices that already had the local folder linked to the same vault (a clone made earlier) hold bases from a different lineage only if they had synced before; their next sync sees the epoch change on probe and uses the "(conflito offline)" copy rule. The report warns when it detects a second `books.yaml` entry for the same folder on this device.
- A re-run of the same job never changes epochs (idempotency). A *new* job over the same folder and vault yields `exists` for identical notes, so epochs are stable.

### 2.8 `vault sync` after linking

`vault sync` gains a **create path** for notes unknown to the server only when the book is linked and the setting of §3.3 allows it: unknown-id files are sent through `POST .../import` (single-entry batches, `on_conflict=keep_both`) instead of being skipped. With the setting "ask" they are listed as "N novas notas aguardando envio". The `skipped` counter stays for files that are not notes.

## 3. Automatic or asking

### 3.1 Settings (registered in `spec/settings/registry.yaml`, SPEC-SETTINGS)

| id | scope | values | default |
|---|---|---|---|
| `books.new_local_policy` | account | `ask` / `auto` / `local` | `ask` |
| `books.new_local_server` | account | the server this account's `auto` targets (the account itself) | the account's server |
| `book.placement` | book | `local` ("Sempre local") / `sync` ("Sincronizar com...") / `unset` | `unset` |
| `book.external_new_files` | book | `send` / `ask` | `send` |

"Account scope" settings travel with the account (SPEC-SETTINGS scopes), so they follow a person across devices. `book.placement` is per device (it is a statement about this folder), stored in `books.yaml` next to the entry as `placement:` (byte-identical output between Apple and TUI, SPEC-LIVROS §2.3).

### 3.2 New local books

When a book is created locally (new folder, `lumi books new`, "Ligar pasta..."), `books.new_local_policy` decides: `ask` shows the choice sheet (Keep local / Upload to <server>), `auto` starts §2 in create mode with the disclosure already accepted for that account (§3.4), `local` does nothing. With several accounts, `auto` applies to the account marked default; if none is, it degrades to `ask`. Per-book `local` always wins over the account policy.

### 3.3 External new files in a linked folder

New `.md`/`.canvas`/attachment files appearing in a linked folder (editor, Finder, git pull) are picked up by the existing file watchers/sync. `book.external_new_files=send` (default) uploads them on the next sync pass through `POST .../import`; `ask` batches them in the status line ("3 novas notas fora do app") with Send / Ignore / Always ignore this path. Ignored paths are stored per book. Files over the server size limit, or in paths the server refuses, are reported, never retried in a loop.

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
| List members, role, since | `GET /api/vaults/:vault/members` (+ `GET .../federated-members`) | `member.read` |
| Change role / remove | `PATCH`, `DELETE .../members/:user` | `member.manage` |
| Roles, incl. custom | `GET/POST .../roles`, `PATCH/DELETE .../roles/:role` | `role.manage` |
| Invites (link, or to a user) | `GET/POST .../invites`, `DELETE .../invites/:token` | `invite.manage` |
| Access history | `GET /api/vaults/:vault/audit` | `audit.read` |
| Transfer ownership | `POST .../transfer-ownership` | owner |

(Exact capability names follow `server/internal/capguard`; the implementer MUST read them from there rather than from this table.)

UI contract: members sorted by role then name, each row with role chip, "desde <date>" (`joined_at`), and for federated members the home server. Role change is an inline select; remove has an inline confirm. The audit tab filters by actor, action class (access, content, settings, federation) and range, and never shows note content.

**Gaps (to be built, in order of value):**
1. `joined_at` and `invited_by` in the members payload (verify; add if missing).
2. Audit filters (`actor`, `action`, `since`, `until`, cursor) on `GET .../audit`.
3. Invite to a *user* (not a link): `POST .../invites {"user":"<username>"}` returning a pending invite delivered through the SSE feed as `vault.access`. If it does not exist, link invites remain the only path (D5).
4. Per-folder access: **out of scope**; the panel states "acesso é por livro".
5. A "who can see this book" summary (counts by role, pending invites, federation peers) in one call for the overview screen; clients may compose it from existing calls first.

## 5. Taking a book off the server

| Action | Effect | Guard |
|---|---|---|
| **Desligar** (exists) | Binding removed; the server vault is untouched; the folder becomes a local book. | none beyond a confirm |
| **Tirar do servidor e manter local** | Verified full download, then deletion of the server vault. | `vault.manage` (owner), double confirm |
| **Transferir a posse** | Ownership moves to a member, who must be an Admin; the caller becomes Admin. | owner |

"Remove from server, keep local", in order:

1. **Preflight**: refuse while a federation or mirror is active (list them; the owner must sever or promote first, §6) and while the book has unresolved sync conflicts.
2. **Full download** into the bound folder (a normal `vault sync` plus attachments), then **verify**: every server note id and path present locally with equal normalised sha256, every attachment sha256 equal, counts match `GET /api/vaults/:vault/changes` head. Verification failure aborts with a list; nothing is deleted.
3. **Optional export** (zip) offered, always, because the next step is irreversible.
4. **Double confirm**: first the summary (members who lose access, notes and attachments to be erased on the server, and that other members' local copies are wiped by their clients), then typing the book name. Requires `vault.manage`.
5. **Delete** via the existing vault delete. The server emits `vault.revoked` with `reason: "removed_by_owner"` to every member's feed and an audit entry `vault.delete`; `vault.revoked` already makes clients wipe replicas after offering an export (CLAUDE.md "Offline"). Members get a feed notice "O dono tirou <livro> do servidor" before the wipe, with the export offered.
6. **Rebind**: the owner's `books.yaml` entry loses `vault_id`; the folder stays a local book. Other members' copies are not converted to local books by the app; their export is their choice. (D4 on whether members may keep a local copy automatically.)

Ownership transfer: the panel's "Transferir a posse..." lists members with a role at least Admin, needs a typed confirmation, calls `POST .../transfer-ownership`, and emits `vault.access` to both people. Leaving a book you own without transferring is refused with a pointer to transfer or remove.

Data erasure on the server follows LGPD: deletion removes notes, Yjs updates, snapshots, files and FS mirror; backups age out under the server's retention (declared in `GET /api/info`, D10).

## 6. More than one server

### 6.1 Model

A book has exactly one **home** server (SPEC-LIVROS: a bound book syncs with a single server). Other servers hold it in one of two relations, both existing:

- **Federation** (`/vaults/:vault/federations`): the other server is a full replica with its own members; edits flow both ways; the home enforces a capability ceiling per link.
- **One-way mirror** (SPEC-ESPELHO-SELADO A1-A13): a read-only copy for backup, reading elsewhere or publishing; home only sends.

The panel shows both under "Servidores" and offers **Adicionar espelho...** / **Federar...** wizards that call the existing admin/user flows (A13 user API, federation invites). A client binds to one home; it never writes to a mirror (the server answers `4403 read_only` / `409 vault_read_only`).

### 6.2 Per-book server view

For each server relation: URL, relation (home / federated / mirror / published), health in the 7 states of SPEC-LIVROS §4 mapped to the link (`live`, `lagging`, `paused`, `severed`, `erasure_lagging`), `home_seq` vs the follower's, **last push** timestamp, notes behind, and actions (pause, resume, resync, remove, promote). Data comes from the existing federation/mirror status endpoints; a single `GET /api/vaults/:vault/servers` aggregate is a convenience, not a requirement (§8).

### 6.3 Changing the home ("migrate")

Two supported paths; both preserve CRDT histories because they keep the same vault UUID and note epochs.

**Planned migration (both servers up).** Add the target as a one-way mirror (full backfill, epochs adopted, A7), wait until `lagging == 0` and the integrity pass is clean, make the source read-only (stop writers: a vault-level freeze through role clamp), run `mirror promote <vault> --confirm` on the target (CLI only, as today), then on the old server turn the book into a mirror of the new home (it joins as a mirror per A12 "Re-linking is a new federation"). Clients use "Trocar servidor" (SPEC-LIVROS §2.4), keeping their Y.Docs and replicas.

**Disaster migration (old home gone).** `mirror promote` on the surviving mirror; same result minus whatever the mirror had not yet received.

What is **kept**: vault UUID, note ids, CRDT histories and `crdt_epoch` values, files, role definitions (as local `vault_roles`).
What is **lost or changes**, stated precisely:
- members that are not `<username>@<new server>` and do not exist locally are **not carried over** (A12); they must be re-invited and re-sign in on the new server;
- sessions, `lpk_`/`lpc_` tokens, publish settings, calendar tokens and AI consents are server-local and do not move;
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
- Web: a view in the book chip's switcher ("Gerenciar livros..."). Mac: a window/sheet plus the existing `CommandMenu("Livro")`. TUI: `lumi books` full-screen table and the same menu in the `lumi vault manage` view.

**Keys.** Follow SPEC-KEYMAP: `Space s` already opens "sync and share" (`gs`); the overview is the *landing page of `gs`*, so no new leader is allocated. Inside the screen: `j/k` move, `/` filter, `Enter` open, `.` or `m` open the action menu, `p` People, `s` Servers, `u` Link (upload), `x` take off server (typed confirm, never a single key), `Esc` close. Palette entries and `:` commands: `:livros` (alias `:books`) opens the screen, `:ligar` runs §2 for the current book. A key change updates `docs/SPEC-KEYMAP.md` and `spec/vectors/keymap` together; before shipping, grep that `p`, `s`, `u`, `m`, `x` do not clash with the `gs` context's existing bindings (none found at the time of writing for a `Space b` prefix; `Space s` is taken as stated).

All screens are fully keyboard-operable and have mouse equivalents; motion follows DESIGN-LANGUAGE and turns off under Reduce Motion.

## 8. Server surface summary

| Route | New? | Purpose |
|---|---|---|
| `POST /api/vaults/:vault/import` | **new** | batch import with dry-run, idempotent, conflicts (§2.4) |
| `GET /api/vaults/:vault/audit` filters, `joined_at` in members | extend | §4 gaps 1-2 |
| `POST /api/vaults/:vault/invites {"user"}` | new if missing | §4 gap 3 |
| `GET /api/vaults/:vault/servers` | optional | aggregate home + federations + mirrors + last push (§6.2) |
| Feed `vault.revoked` `reason:"removed_by_owner"` | extend | §5 |

Everything else (notes, files, members, roles, invites, transfer, federation, mirrors, delete, changes) exists.

## 9. Security, LGPD and failure modes

- **Authorization**: every route checks per-vault capabilities; import never exceeds the caller's role; agent tokens are excluded; mirror books reject import.
- **Data minimisation**: the manifest and job file hold paths, hashes and keys, no content and no secrets; reports never include note text; audit stores counts.
- **Consent**: §3.4 is mandatory and per (book, server); `auto` policies record the consent once at policy-set time with the same disclosure text for the account, and the first actual upload still lists counts.
- **Path safety**: server and client reject traversal, absolute paths and reserved names on import (same rules as `cmd_vault_clone.go`).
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
| Download verify fails on removal | nothing deleted (§5.2) |
| Member offline during removal | their replicas wipe on next feed connect; export offer shown first when possible |
| Mirror lagging at migration | UI blocks the final step |

## 10. Rollout waves

- **L0 (server)**: `POST .../import` with dry-run, idempotency, conflicts, audit; `vault.revoked` reason; members/audit extensions; vectors (§11).
- **L1 (TUI)**: `lumi books link --create/--into`, job file, resume, report, `vault sync` create path; disclosure prompt.
- **L2 (Apple, web)**: link action, progress and report, "Pessoas" tab on existing endpoints, overview screen (shared state reducer reused).
- **L3**: policies and settings (§3), external-file handling, "Sempre local".
- **L4**: take-off flow (verify, double confirm, feed notice), ownership transfer UI.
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
