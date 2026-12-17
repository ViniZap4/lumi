---
paths:
  - "server/**"
  - "web-client/**"
  - "tui-client/**"
  - "apple-client/**"
  - "spec/**"
  - "SPEC.md"
  - "docs/CRDT-CLIENT-PROTOCOL.md"
  - "docs/SPEC-LIVROS*.md"
  - "docs/SPEC-ENTERPRISE.md"
  - "docs/SPEC-AI.md"
  - "docs/SPEC-ESPELHO-SELADO.md"
---

# Architecture: books, sync, offline and auth

```
┌─────────────────┐  ┌──────────────┐  ┌──────────────────┐  ┌──────────────┐
│   TUI Client    │  │  Web Client  │  │   Apple Client   │  │ Admin panel  │
│ (Go + Bubbletea)│  │  (Svelte 5)  │  │    (SwiftUI)     │  │ (SvelteKit   │
└────────┬────────┘  └──────┬───────┘  └────────┬─────────┘  │  BFF, node)  │
  3-way /diff REST    Yjs WS (ticket)     Yjs WS (ticket)     └──────┬───────┘
  + SSE feed          + REST + SSE        + REST + SSE               │ /admin/v1
         └──────────────────┼───────────────────┘                    │ (lpa_ token)
                  ┌─────────▼──────────────────────────────────────────▼┐
                  │  lumi-server: public API :8080 │ admin API :8081     │
                  │  Fiber + cgo yrs, federation relay to other servers │
                  └─────────┬────────────────────────────────────────────┘
              ┌─────────────┴────────────┐
       ┌──────▼──────┐         ┌─────────▼─────────┐
       │  Postgres   │         │   Filesystem      │
       │ users/vaults│         │  <vault>/notes/   │
       │ roles/audit │         │  Markdown + YAML  │
       │ Yjs state   │         │ (source of truth) │
       └─────────────┘         └───────────────────┘
```

### Books, sync and offline
- **Accounts and books:** a client holds many accounts (one per `server_url` + `username`), each with many books. A federated book binds to its home server by default. Renaming a bound book renames it for everyone (needs `vault.manage`).
- **Feed:** each account opens `GET /api/events` (SSE, Bearer only). Events are `hello`, `vault.head`, `vault.access`, `vault.updated`, `vault.revoked`, `session.ended` and `reconnect`, with a ping every 25 s. On a head change the client catches up with `/changes?after=N`; a `410 resync_required` means a full resync.
- **Live editing (web, Apple):**
  - `POST /api/vaults/:vault/notes/:id/ws-ticket` (body `{"mode":"edit"|"read"}`, default edit) returns `{ticket, expires_at, crdt_epoch, mode}`. The ticket is single-use, valid 30 s, and goes in the WS URL as `?ticket=`. `?token=` on the WS is deprecated.
  - A read ticket needs only `note.read` (Viewers, mirror books): the socket joins empty and never sends a doc-changing update. The server closes it with `4403 read_only` (terminal, no reconnect loop) if it does, and with `1012 mirror_rebuild` (rejoin, same epoch) when a mirror rebuilds the note.
  - Every edit reaches Yjs as minimal ranged ops, never replace-all. Undo only reverts the user's own edits.
- **Offline (web, Apple):**
  - After the first SyncStep2, each note keeps a persisted replica: IndexedDB `lumi-offline` on the web, `Application Support/lumi/replicas/` on Apple. Replicas are keyed by server, account, vault and note.
  - A cold offline open is editable, and edits merge on reconnect.
  - "Pendente" tracks unsent edits. Sign-out, `session.ended` or `vault.revoked` wipes the replicas (LGPD) after offering an export.
  - The web also has a service worker (`/sw.js`) that precaches the app shell and never `/api/`.
- **Lineage:**
  - `notes.crdt_epoch` (migration 0008) changes only when a note starts a new CRDT history: create, delete and recreate, init from file, or vault copy.
  - Clients never merge a replica or base into a different epoch. The local text becomes a "<title> (conflito offline)" copy instead.
  - `GET .../state-vector` is the cheap ack and lineage probe. Client close code 4409 means the lineage changed; 4401 `ticket_stale` means the epoch changed between minting the ticket and the upgrade.
- **TUI:** uses REST only. It pushes with a 3-way `/diff` from a base stored in `<UserCacheDir>/lumi/books/<id>.bases/`, and checks the epoch before every push. Editing happens in `$EDITOR`.
- **WS Origin:** a present `Origin` must be on `LUMI_ALLOWED_ORIGINS`. An absent `Origin` (native clients) is admitted and gated by the ticket. Don't route Origin checks through the WS library: it rejects an absent Origin.

### Auth
- **Shared login on a Mac:** the Lumi app and the TUI share `~/.config/lumi/accounts.yaml` v3, which holds no secrets. Each client keeps its own session: the app in the Keychain, the TUI in `tokens.yaml` (0600). They link through one-time PKCE device links (`POST /api/auth/device-links`, `/redeem`), and the app always asks before approving. `logout {"scope":"device"}` signs out the whole Mac (SPEC-LIVROS §8).
- Sessions: `POST /api/auth/login` issues a session token. REST sends `X-Lumi-Token` (or Bearer). Sessions are stored hashed in Postgres, with bcrypt cost 12 and a 30-day TTL.
- An account locks after 10 wrong passwords (`failed_logins`, `locked_until`). Admins can disable or unlock it.
  - Only the right password during a lock gets `423 {"error":"account_locked","retry_after"}` + `Retry-After` (on the admin panel, only for server admins). A wrong password while locked stays `401 invalid_credentials` and doesn't extend the lock; disabled is always `401`.
- First-boot bootstrap uses `LUMI_ADMIN_USERNAME` + `LUMI_ADMIN_PASSWORD` and only runs while the users table is empty. In production these are created for the first deploy and then deleted from the Gitea org secrets. After that, signup is by invite link.
- Per-vault custom roles gate every mutation. Seed roles: Admin / Editor / Viewer / Commenter.
- **AI agents** (`docs/SPEC-AI.md`) use `Authorization: Bearer lpk_…` + `Lumi-Agent-Run`: role ∩ token scope ∩ book `ai_policy`, a default-deny route allowlist (never members/roles/invites/vault.manage/admin), origin `ai:<runtime>`, and destructive or tainted writes wait for a person to approve from a web/apple/tui session.
- **Admin API:**
  - It lives at `/admin/v1` on a separate listener (`LUMI_ADMIN_ADDR`), with `lpa_` tokens minted only via the CLI.
  - The panel (`web-client/admin`, routes in pt-BR) is a BFF: the token stays server-side, and the browser holds the cookie `__Host-lumi_admin` (HttpOnly, SameSite=Strict, ≤12 h).
  - The panel uses CSP nonces and an Origin check on every POST.

