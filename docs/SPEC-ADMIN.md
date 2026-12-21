# lumi admin portal: management, design and keyboard

- Status: **normative** for `server/internal/admin` (`/admin/v1`) and `web-client/admin`. Written 2026-12-06 from the "Portal de admin" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner.
- Amended 2026-12-14 by `docs/SPEC-ENTERPRISE.md` (§2.10, §6 keys, §8 wave E3); 2026-12-21: people and roles in books (§2.11).
- Extends `server/docs/ADMIN.md` (pt-BR, the route reference), `docs/DESIGN-LANGUAGE.md`, `docs/SPEC-KEYMAP.md`, `docs/SPEC-SETTINGS.md`, `docs/SPEC-AI.md`, `docs/SPEC-ESPELHO-SELADO.md`, `docs/SPEC-LIVROS-SERVIDORES.md`.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. The panel stays a SvelteKit **BFF** in front of `/admin/v1`; no new transport, no new listener, no browser-held token (§7).
2. Most of the backlog already exists as API. Only **15 new endpoints** are needed (§3), all under `/admin/v1`, `lpa_`/`lps_` scoped and audited; the rest is panel UI over today's routes.
3. Actions that fork, mint credentials or read content stay **CLI-only**: `mirror promote`, `publish enable`, `token create`, restore, and anything that reads note text (§4).
4. Every destructive action needs a **step-up confirmation** (re-typed password or name plus a single-use code), never only a keypress (§7.2).
5. The panel adopts the app visual language, pt-BR/en, and the shared keymap with an `admin.*` context in `spec/vectors/keymap` (§5, §6).
6. Settings are split by one rule: **editable only if safe to change at runtime and persisted in the database; everything else is read-only with its env value** (§3.9).

## 1. What exists today

| Piece | Where | Behaviour |
|---|---|---|
| Admin API | `server/internal/admin/{http,service,mirror,publish,token,ratelimit,listen}.go`, `server/docs/ADMIN.md` | Separate listener `LUMI_ADMIN_ADDR`; `lpa_` tokens (CLI only) and `lps_` sessions (12 h, `POST /session`, server_admin username+password). Cursor-paged lists, `{"error","detail"}` errors. |
| Routes | `ADMIN.md` "Rotas" | `status`; users (list, get, create, password, disable, enable, unlock, server-admin, delete with LGPD erase); sessions (list, revoke, revoke all of a user); vaults (list, get, members, delete); federations (list, get, revoke, pause, resume, resync); invites (list, revoke); tokens (list, revoke); `audit` (filters: scope, user, vault, action, since, until). |
| Panel | `web-client/admin/src/routes/(painel)/{usuarios,usuarios/[id],cofres,cofres/[id],federacoes,convites,sessoes,tokens,auditoria}` plus `entrar`, `sair`, `tema` | Pt-BR routes, one page server file per page, `lib/server/guard.ts` (`isPublic`, `sameOrigin`). |
| Hardening | `web-client/admin/src/hooks.server.ts` (+ `hooks.server.test.ts`) | Cookie `__Host-lumi_admin` (HttpOnly, SameSite=Strict, at most 12 h), CSP nonces, `Referrer-Policy: same-origin`, COOP/CORP `same-origin`, Origin check on every POST. |
| CLI-only | `lumi-server token create/revoke`, `mirror promote --confirm`, `publish enable/disable/list`, `admin grant/revoke/list` | `mirror list/status/pause/resume/resync` and `admin grant` already have API routes (`/federations/{id}/…`, `/users/{id}/server-admin`); the panel does not yet cover all of them. |
| Metrics | `LUMI_METRICS_ADDR`, `server/internal/metrics` | Prometheus, loopback, opt-in. |

Gaps versus the backlog: no panel dashboard, no book size/note-count columns, no AI view, no CSV export, no health/backup view, no editable policies, no LGPD request log, no i18n, no keyboard layer beyond browser defaults.

## 2. Management areas

Legend: **E** exists (API), **P** panel work only, **N** new endpoint (§3).

### 2.1 Users
- E: create, disable, enable, unlock, set password, `server-admin` toggle, delete, list/filter, sessions list and revoke, revoke-all (`DELETE /users/{id}/sessions`).
- P: user page shows last access, devices (sessions grouped by `client`), lock state, owned books; actions bound to keys (§6).
- N: `last_seen_at` and `sessions` counts in the user list (field additions, not routes). Setting a password stays admin-set and one-time displayed; the panel SHOULD offer a generated password and MUST NOT store it.
- Removing `server_admin` from the last active admin is refused (existing rule); a panel user MUST NOT disable or demote themselves while signed in (server returns `409 self_action`, new rule, no new route).

### 2.2 Books
- E: list, get, members, delete. Adding, re-roling and removing people: §2.11.
- P: columns for slug, owner, members, notes, size, last activity, mirror/publish badge. `?q=` filter exists.
- N: `GET /vaults` gains `notes`, `bytes`, `members`, `last_activity_at` (additions, computed from `vault_files`/`notes` aggregates, cached 60 s); `POST /vaults/{id}/transfer`, `POST /vaults/{id}/archive`, `POST /vaults/{id}/unarchive`, `PATCH /vaults/{id}/ai-policy`, `GET /publish` (read-only list).
- Archive: the book becomes read-only for everyone (`vault.archived_at`; writes get `423 vault_archived`), clients show a banner, WS joins as read. Delete requires an archived book **or** the double confirmation in §7.2.
- Transfer: new owner must be an active local member; the previous owner keeps Admin role. Federated books refuse transfer (`409 federated`).
- Publish: `enable` stays CLI (§4); `disable` is a panel action via the existing `publish` service (`POST /publish/{vault}/disable`, counted in §3).

### 2.3 Invites
- E: list, revoke.
- N: `POST /invites` `{vault_id, role, max_uses?, expires_at?}` (admin-side create for onboarding; response carries the link once) and `GET /invites/{id}/uses` (who redeemed, when). Limits (`max_uses`, `expires_at`) are enforced by the existing redeem path; if a column is missing the migration is the next free number.

### 2.4 Federation and mirrors
- E: list, get, revoke, pause, resume, resync, `erasure_lagging` on the origin side.
- P: panel page lists linked servers and per-link state (7-state vocabulary of SPEC-LIVROS), lag, pending deletes, `erasure_lagging` as a red dot with a count on the dashboard; pause/resume/resync buttons and keys. This closes the "mirror actions only in the CLI" gap with **no new endpoint**.
- Not moved: `mirror promote` (§4).

### 2.5 AI
- N: `GET /ai/tokens?user=&vault=&state=` (all `lpk_` tokens: owner, scope, last used, runs 24 h/30 d), `DELETE /ai/tokens/{id}`, `POST /ai/tokens/revoke` `{user?, vault?, all?: true}` (bulk, step-up), `GET /ai/confirmations` (pending approvals, read-only).
- Approvals: the panel **shows** pending confirmations and their age but cannot approve or reject; approval remains a human action from a web/apple/tui session of the book (SPEC-AI: the approver reads the diff in context). Revoking the token is the admin lever.
- Consumption: runs and tainted-write counts per agent, from `agent_runs` (server-computed, no content).

### 2.6 Audit
- E: `GET /audit` with filters and cursor.
- N: `GET /audit/export?…same filters…&format=csv|ndjson` streams CSV (`id,at,actor,vault,action,target,origin,ip_hash`) or NDJSON (`ip_hash` is a per-export salted SHA-256), hard cap 100 000 rows per call, content-disposition attachment, **itself audited** (`admin.audit.export`). Free-text search `q` is added to `GET /audit` (matches action and target, never note bodies).
- IPs are stored hashed or truncated as today; the export MUST NOT widen that.

### 2.7 Server health
- E: `GET /status` (version, schema, pending migrations, counts, feed connections).
- N: `GET /health` returns `{disk:{path,free,total}, postgres:{up,size_bytes,latency_ms}, yjs_state_bytes, ws:{connections,by_user_max}, sse:{connections}, backups:{last_at,last_bytes,last_ok,dir}, migrations:{applied,pending,dirty}, mirror:{lagging_links,erasure_lagging}}`.
- Backups: the server reads a **manifest** written by the deploy job (`deploy/compose.prod.yaml` backup step) at `LUMI_BACKUP_MANIFEST` (JSON: time, bytes, ok, checksum). The panel shows it read-only. **Restore is CLI/ops only** (§4); the panel shows the documented command, never runs it.
- Alerts surface on the dashboard: disk under 15 % free, last backup older than 36 h or failed, dirty or pending migrations, `erasure_lagging`.

### 2.8 Limits and policies
See §3.9. Covers open vs invite-only signup, `LUMI_MAX_FILE_MB`, `LUMI_WS_MAX_USER_CONNECTIONS`, session TTL.

### 2.9 LGPD
- E: `DELETE /users/{id}?delete_owned_vaults=true` (erase, audited, reaches admin audit rows).
- N: `POST /users/{id}/export` creates an export job (account data, memberships, sessions metadata, audit rows about the user, owned-book archive when asked) and returns `202 {request_id}`; `GET /lgpd/requests?kind=export|erase&state=` is the request log (who asked, who executed, when, state, deadline). The file is fetched once through the BFF (`GET /lgpd/requests/{id}/download`, single use, 24 h, counted in §3) and is never kept after download.
- Request log rows hold ids and timestamps only, never exported content. A 15-day SLA clock (LGPD art. 19) is shown; overdue requests count on the dashboard.
- Erasure is the existing route plus a log row; it requires the §7.2 step-up with the username re-typed.

### 2.10 Organization, groups, access, identity providers, policies (`docs/SPEC-ENTERPRISE.md`)

Added 2026-12-14 for the enterprise epic (LUMI-154). The routes are listed in SPEC-ENTERPRISE §15.1 and are **not** counted in §3's 14; they follow every rule of this document (same auth, audit, paging, step-up §7.3, BFF only).

- **Organization** (`/org`): name, owners and admins, default org role; create, delete (only when empty). Several per server: `/orgs…`, SPEC-ENTERPRISE §22. Panel page `organizacao`.
- **Groups** (`/groups`, `/groups/tree`): tree with re-parent (depth 5, cycle check), members with `owner|maintainer|member`, IdP-managed badge, the group's grants. Panel page `grupos`.
- **Access** (`/access/matrix`, `/vaults/{id}/grants`, `/vaults/{id}/folders`, `/access/history`): users × books with level and the reason chain (`via`, `ceilings`), never content or note paths; CSV export audited like §2.6. Personal books show metadata only (SPEC-ENTERPRISE §7). Panel page `acesso`; book pages gain kind, grants, read-only and restricted-folder counts.
- **Identity providers** (`/providers`, `/providers/{id}/mappings`, `/providers/{id}/test`, `/users/{id}/identities`): OIDC and GitHub; secrets write-only (shown as "definido"); "Testar login" is a dry run. Panel page `provedores`.
- **Policies**: rows of §3.9's `server_settings` registry: `password_login` (`enabled|admin_only|disabled`, with the lock-out guard of SPEC-ENTERPRISE §12), `mfa` (`off|optional|required|required_for_admins`), `sso_session_ttl`, `audit_retention_days` (30–3650, default 365 once an organization exists), `org.default_role`. Panel page `politicas` (the §5 rail entry "Políticas", `g p`).
- **Trusted servers** (`/trusted-servers`): federation v2 org trust (SPEC-ENTERPRISE §14); shown in the existing Federação page.
- §4 still holds: nothing here reads note content; `lpa_` minting, `mirror promote` and `publish enable` stay CLI-only, and so do the break-glass commands of SPEC-ENTERPRISE §12 (`policy set password_login enabled`, `user set-password`, `user mfa-reset`, `secrets rotate`).
- Panel SSO login (SPEC-ENTERPRISE §9.10) is allowed only for accounts that already have `server_admin`; with MFA the §7.3 step-up asks the second factor too (closes owner decision 1's "later wave").

### 2.11 People and roles in a book (normative, 2026-12-21)

A server admin adds a person to a book, changes their role or removes them, from the book or from the person. It works on a server with no organization. It never touches note content.

**Routes** (`/admin/v1`; `{id}` book, `{user}` account id; bodies are strict JSON, unknown fields refused):

| Route | Session | Step-up | Answer |
|---|---|---|---|
| `GET /vaults/{id}/members` (exists) | `lpa_` or `lps_` | no | `200 {members, roles}`; this is the role list, no new route. `roles[]` gains `level` and `sensitive` |
| `PUT /vaults/{id}/members/{user}` `{"role_id": "<uuid>"}` | `lps_` only | when it widens or is sensitive | `201` added, `200` changed or unchanged; body = one `Member` |
| `DELETE /vaults/{id}/members/{user}` | `lps_` only | when the removed role is sensitive | `204` |
| `GET /users/{id}/books?q=&limit=&cursor=` | `lpa_` or `lps_` | no | `200 {items, next_cursor}`, the same access seen from one person |

`GET /access/matrix?vault=` and `?user=` stay as they are (ids, level, `via`, `ceilings`). The new `GET /users/{id}/books` exists because the matrix has no book names, no direct role and no paging.

**Shapes**

```json
// Member (unchanged): PUT answers one of these
{"user": {"id": "…", "username": "ana"}, "display_name": "Ana", "role": {"id": "…", "name": "Editor"},
 "owner": false, "joined_at": "2026-12-21T22:00:00Z"}

// Role in GET /vaults/{id}/members: level and sensitive are new
{"id": "…", "name": "Editor", "seed": true, "members": 3, "level": "edit", "sensitive": false}

// GET /users/{id}/books item
{"vault": {"id": "…", "slug": "time", "name": "Time", "kind": "standard"},
 "owner": false, "level": "edit", "via": ["direct", "group:eng"], "ceilings": [],
 "direct": {"id": "…", "name": "Viewer"},
 "groups": [{"group": {"id": "…", "slug": "eng", "name": "Engenharia"}, "role": {"id": "…", "name": "Editor"}, "inherited": false}],
 "org": null,
 "managed": true, "managed_reason": null}
```

- `level ∈ admin|edit|comment|read|none` (SPEC-ENTERPRISE §6.6). `sensitive` is the §15.2 test: the role holds a wildcard, `members.*`, `roles.*`, `vault.*`, `folder.manage` or `book.kind`.
- `direct` is the direct role or `null`. `groups` holds one row per applicable group grant; `inherited` is true when it arrives through an ancestor. An owner of the owning group has a row with the book's seed `Admin` role. `org` is `{"role": {id, name}}` for an organization grant, else `null`. Without an organization `groups` is `[]` and `org` is `null`.
- `managed: false` means the two write routes refuse this book; `managed_reason ∈ personal|mirror|federated`. A federated follower's `level` comes from the federation-aware resolver. Rows sort by book slug, then id; `q` matches slug and name; the limit rules are those of the other lists. Personal books appear as metadata, only for their owner.

**Rules**

1. **Person, not token.** Both writes need an `lps_` session: an `lpa_` token has no account to attribute or compare (`403 session_required`).
2. **Never oneself.** `PUT` with `{user}` = the session's account is `409 self_action`, whatever the role, the change being a raise or a cut, on every kind of book. `POST /vaults/{id}/self-add` stays the only way in for the actor (group and org books only). `DELETE` of oneself is allowed: it only removes access.
3. **Personal books** take no people: `409 book_kind`. `standard`, `group` and `org` books are accepted. This widens what an admin may do to a `standard` book by these two routes only; grants, folder rules and self-add keep refusing `standard` books.
4. **The owner stays.** Changing the owner's role to anything but the seed `Admin`, or removing the owner, is `409 owner_protected`; removing or demoting the only holder of the seed `Admin` role is `409 sole_admin`. Neither has an override; ownership changes only through a transfer.
5. **Roles come from the book.** `role_id` must be a role of this book, seed or custom (`422 unknown_role`). The admin acts with the owner's standing, so there is no coverage check against the admin's own roles.
6. **Step-up** (`428 step_up_required`, then `POST /admin/v1/step-up`, 5 min): when the new role grants any capability the current direct role does not (an add always does), or when the current or the new role is `sensitive`. The handler MUST test the session's real mark (`Token.SteppedUp`); `entActor`/`entPerson` set `StepUp: true` and MUST NOT be used as the proof.
7. **Mirrors and followers.** A one-way mirror on this server: `403 mirror_read_only`. A two-way follower: `409 federated` (home decides who its people are; a local row would be ignored). On the **home** side both routes work, and the change goes to followers in the next signed control state (`ControlChanged`).
8. **Disabled accounts** can be removed or narrowed, never added or widened (`409 conflict`, detail `the account is disabled`). Archived books: `PUT` is `423 vault_archived`, `DELETE` works.
9. With SPEC-ENTERPRISE §22 (wave M1) a person outside the organization of a `group` or `org` book cannot be added to it: `422 unknown_user`, after the account lookup.
10. **Same role** is a `200` with no write, audit row, notice or step-up.
11. **One transaction**: lock the `vaults` row (`FOR UPDATE`), re-read kind, owner, archive state and the seed-Admin count, set `lumi.actor_id`, write `vault_members` and the audit row, commit. The public `PATCH`/`DELETE /api/vaults/:vault/members/:user` MUST take the same lock, so two concurrent removals cannot leave a book with no Admin. A `PUT` that adds sets `invited_by` to the admin and deletes a pending invite addressed to that account for this book.
12. **Propagation** is SPEC-ENTERPRISE §6.7: after commit invalidate `(book, user)`, call `AccessChanged` and `ControlChanged`; live sockets re-resolve within 5 s (`4403` when read or edit is lost). Removing the direct role does not remove access that a group or the organization still gives; the panel says so, from `groups`/`org`.

**Refusal order** (first match answers): `401` → `403 session_required` → `400 validation_failed` (body; `field: "role_id"`) → `404 not_found` (book) → `409 book_kind` → `403 mirror_read_only` → `409 federated` → `404 not_found` (account; for `DELETE`, not a direct member) → `409 self_action` → `422 unknown_role` → unchanged `200` → `409 owner_protected` → `409 sole_admin` → `409 conflict` (disabled) → `423 vault_archived` → `428 step_up_required`. Step-up comes last so nobody types a password for a change that cannot happen. New on the admin API but not new codes: `owner_protected`, `sole_admin` (public members routes), `federated`, `self_action`, `vault_archived` (this spec); the admin error mapper must render the first two instead of the generic `conflict`.

**Audit.** Existing actions, one row with the book's `vault_id` and the admin's `user_id`: `member.add` `{member_user_id, role_id, role, via: "admin"}`, `member.role_change` `{member_user_id, role_id_old, role_id_new, role_old, role_new, via: "admin"}`, `member.remove` `{member_user_id, role_id, role, via: "admin"}`; all with `actor: "admin"` and `token_id`. No note title, path or id. The row is in the book's own audit, so its Admins can read it. `access_history` is written by the existing trigger.

**Notices** (live feed, not replayed offline, like self-add):

- every book Admin except the actor and the person: `vault.access` `{reason, actor}` with `reason ∈ admin_member_add|admin_member_role|admin_member_remove` (`Notice`);
- the person: the ordinary `vault.access` or `vault.revoked`, plus a `notice` event `{reason, vault_id, actor}` (`UserNotice`), which also reaches someone who just lost the book.
- Clients without copy for a reason ignore it, as today.

**Residual risk.** An admin can give access to a second account they control. It is attributed, stepped up, audited in the book and announced to its Admins, so it is detectable, not impossible (SPEC-ENTERPRISE R8).

**OpenAPI**: `putVaultMember`, `deleteVaultMember` (tag `vaults`), `listUserBooks` (tag `users`); schemas `PutVaultMember {role_id: uuid, required, additionalProperties: false}`, `UserBook`, and the two additive `Role` fields. Same commit as the handlers (`openapi_drift_test`).

**Named tests** (server): `TestAdminMembers_AddChangeRemove_NoOrg`, `TestAdminMembers_TokenRefused`, `TestAdminMembers_SelfRefusedOnEveryKind`, `TestAdminMembers_SelfRemoveAllowed`, `TestAdminMembers_PersonalRefused`, `TestAdminMembers_OwnerAndSoleAdminProtected`, `TestAdminMembers_ConcurrentRemovalsKeepAnAdmin`, `TestAdminMembers_ForeignRoleRefused`, `TestAdminMembers_StepUpMatrix` (add, widen, narrow, sensitive old, sensitive new, unchanged), `TestAdminMembers_StepUpUsesSessionMark`, `TestAdminMembers_MirrorAndFollowerRefused`, `TestAdminMembers_HomeChangeReachesFollower`, `TestAdminMembers_SocketsClosedWithin5s`, `TestAdminMembers_NoticesAdminsAndPerson`, `TestAdminMembers_AuditHasNoPaths`, `TestAdminMembers_DisabledAndArchived`, `TestAdminMembers_PendingInviteCleared`, `TestAdminUserBooks_DirectGroupsOrg`, `TestAdminUserBooks_PersonalMetadataOnly`, `TestAdminUserBooks_NoOrg`. Panel: page actions for add, change and remove, the `428` retry, pt-BR/en parity, keyboard-only run.

## 3. New endpoints (minimal)

All under `/admin/v1`, same auth, same `{"error","detail"}` errors, same cursor paging, **every call audited** with the admin actor and (for `lps_`) the session id. Reads are audited only for LGPD data and exports.

| # | Route | Notes |
|---|---|---|
| 1 | `POST /confirmations` `{action, target}` | step-up (§7.2); returns `{code, expires_at}` (60 s, single use) |
| 2 | `POST /vaults/{id}/transfer` `{to_user}` | step-up |
| 3 | `POST /vaults/{id}/archive` | |
| 4 | `POST /vaults/{id}/unarchive` | |
| 5 | `PATCH /vaults/{id}/ai-policy` | same schema and validation as the book-owner endpoint (SPEC-AI); records an `ai_consents` ledger entry marked admin |
| 6 | `GET /publish` | read-only list of publish mirrors |
| 7 | `POST /publish/{vault}/disable` | |
| 8 | `POST /invites` `{vault_id, role, max_uses?, expires_at?}` | |
| 9 | `GET /invites/{id}/uses` | |
| 10 | `GET /ai/tokens` / `DELETE /ai/tokens/{id}` / `POST /ai/tokens/revoke` / `GET /ai/confirmations` | one logical group; counted as 1 |
| 11 | `GET /audit/export` | CSV |
| 12 | `GET /health` | |
| 13 | `GET /policies` / `PUT /policies/{key}` | §3.9 |
| 14 | `POST /users/{id}/export`, `GET /lgpd/requests`, `GET /lgpd/requests/{id}/download` | one logical group; counted as 1 |
| 15 | `GET /users/{id}/devices` | optional sugar over `GET /sessions?user=`; MAY be dropped in favour of grouping client-side (recommended: drop, count is then 14) |

People in books (§2.11) adds `PUT`/`DELETE /vaults/{id}/members/{user}` and `GET /users/{id}/books`, outside this count.

Additions to existing responses (no new routes): book `notes`, `bytes`, `members`, `last_activity_at`; user `last_seen_at`, `sessions`; audit `q`. Enterprise additions (SPEC-ENTERPRISE §15.1): book `kind`, `group`, `read_only`, grant and restricted-folder counts; user `org_role`, `groups`, `identities` (provider and dates only), `mfa` (enrolled kinds).

### 3.9 Env versus editable policy

The rule, aligned with `docs/SPEC-SETTINGS.md` (registry rows, validation, instant apply):

- A server policy is **editable** when (a) a wrong value cannot lock the operator out or cause data loss, (b) the process can apply it without restart, and (c) it is not a secret or an address. Editable values live in a `server_settings` table (key, value, `updated_by`, `updated_at`), win over the env default, and every change is audited with old and new value.
- Everything else is **read-only** in the panel and shows the effective env value plus the variable name: listener addresses, secrets, `LUMI_ALLOWED_ORIGINS`, `LUMI_ADMIN_*`, `LUMI_PUBLISH_ENABLED`, `LUMI_METRICS_*`, federation toggles.
- A registry row declares `{id, env, type, min, max, default, editable, applies: live|restart}`. The panel renders from `GET /policies`; it never hard-codes the list.

| Setting | Env | Editable | Bounds |
|---|---|---|---|
| Signup mode `registration`: `open|invite-only` (LUMI-357) | `LUMI_REGISTRATION` | yes, live; the panel's value wins over the env, reads that fail close signup | `open` needs a confirmation naming the exposure and step-up; `invite-only` needs neither |
| Max attachment size | `LUMI_MAX_FILE_MB` | yes, live | 1 to 200 |
| WS connections per user | `LUMI_WS_MAX_USER_CONNECTIONS` | yes, live | 4 to 256 |
| Session TTL | today fixed 30 d | yes, new sessions only | 1 h to 90 d |
| Mirror erasure SLA | `LUMI_MIRROR_ERASURE_SLA` | read-only | env |
| Admin session TTL | 12 h | read-only | fixed by §7 |

Lowering a limit never disconnects or deletes anything that already exists.

## 4. CLI-only versus panel

| Action | Panel? | Why |
|---|---|---|
| `mirror list/status/pause/resume/resync` | **Yes** (existing routes) | Reversible, no data loss, already scoped by link. |
| `admin grant/revoke` | **Yes** (existing route, step-up) | Panel login already needs `server_admin`; self-demotion and last-admin guarded. |
| `mirror promote --confirm` | **No** | Forks a book away from its origin and cannot be undone; a stolen admin session must not be able to do it. Needs a shell on the host. |
| `publish enable` | **No** | Exposes content anonymously to the internet and needs three consents; a human at the host. |
| `publish disable`, `publish list` | Yes | Disabling reduces exposure; listing is read-only. |
| `token create` (`lpa_`) | **No** | A token minted from a token or a browser session is privilege escalation; mint only on the host. `token list/revoke` stay in the panel. |
| Backup restore, `migrate down` | **No** | Destroys current state; ops only. |
| Reading note text, agent approvals | **No** | Admins manage, they do not read content (zero-knowledge posture, SPEC-AI approvals are human-in-book). |
| Delete user/book, archive, transfer, bulk AI revoke | Yes, with §7.2 | Reversible only by backup; needs step-up and names re-typed. |

## 5. Design

Follows `docs/DESIGN-LANGUAGE.md`; the panel imports the shared tokens (`web-client/admin/src/lib/theme.css`, `theme.ts`, the same 12 themes) instead of keeping a private palette.

- **Shell:** left rail on wide screens (Painel, Usuários, Livros, Convites, Federação, IA, Auditoria, Saúde, Políticas, LGPD; with the enterprise pages also Organização, Grupos, Acesso, Provedores de login), top bar with the live sync-style dot for the API, the signed-in admin and theme/language. The rail lives in `lib/nav.ts`.
- **Dashboard (`/`):** tiles (active users 24 h/7 d, books, notes, disk used, Yjs state size, WS and SSE connections, syncs per hour) and simple charts (small line/bar, same chart colours for light and dark per the `dataviz` guidance, always with a table fallback). Alerts strip first: backups, disk, migrations, `erasure_lagging`, LGPD overdue. Tiles are links to the filtered list.
- **Motion:** named springs and staggered list entry from the design language; the status dot pulses only when healthy data arrives; everything off under Reduce Motion and `prefers-reduced-motion`; never above 220 ms on interaction.
- **Tables:** dense (row height 36 px desktop), sticky header, right-aligned numbers with tabular figures, relative times with the absolute time in a tooltip, sortable server-side columns, cursor "Carregar mais" plus `G`-to-end behaviour, column chooser, row focus ring that matches the keyboard cursor.
- **Empty states:** one sentence of what the list is, one action (for example "Nenhum convite ativo" with "Criar convite"). **Error states:** the server `error` code mapped to a human sentence, the request id, a retry button, and a distinct "painel sem conexão com a API" banner; a failed tile never blanks the dashboard.
- **Mobile:** rail collapses to a top sheet; tables become cards with the primary column and two badges; destructive actions open full-height sheets; touch targets 44 px; no hover-only affordance.
- **i18n:** pt-BR is the source; catalogs in `web-client/admin/src/lib/i18n/catalog/<area>.ts` and `<area>.en.ts` (typed `satisfies Catalog<…>`), mirroring the web client pattern, lazy English chunk, `Intl` dates and plurals, language picker (Automático/pt-BR/en) next to the theme control, stored in a cookie (BFF, not `localStorage`). Route paths stay pt-BR (they are identifiers). Parity and hard-coded-copy tests as in the web client. Server error codes and audit action names are never translated.

## 6. Keyboard

Same keymap as the apps (`docs/SPEC-KEYMAP.md`); the admin is a new context family `admin.*` in `spec/vectors/keymap` (`bindings.json`, `family.json`, cases in `keymap.cases.json`), and SPEC-KEYMAP gets one section pointing here. A key change updates both together.

| Key | Context | Action |
|---|---|---|
| `j` `k`, `gg` `G`, counts | `admin.list` | move row focus; `Ctrl-f`/`Ctrl-b` page |
| `/`, `n` `N` | `admin.list` | filter the list (server query after 250 ms), next/previous match |
| `Enter`, `Esc` | `admin.list`, `admin.detail` | open row; back (closes the sheet or confirm first) |
| `h` `l` | `admin.list`/rail | focus rail / content |
| `Space Space`, `Space ;` | all | palette; command line (`:` stays unbound outside the editor) |
| `f` / `F` | all | hint mode over rows, tabs and buttons |
| `?` | all | help sheet and the bottom legend |
| `,` | all | panel settings (theme, language) |
| `Space g …` is **not** used | | `g`-prefixed navigation instead: `g u` users, `g b` books, `g i` invites, `g f` federation, `g a` AI, `g l` audit, `g h` health, `g p` policies, `g r` LGPD, `g d` dashboard; enterprise (SPEC-KEYMAP §4.14): `g o` organization, `g m` groups, `g x` access matrix, `g v` identity providers (`g g` is `gg` and `g s` is sessions, so the brief's `g g`/`g s` were not used) |
| `r` | row | reset or rename (password reset on users; no rename of books) |
| `d` | row | disable (user), delete (book, federation); opens the inline confirm |
| `e` / `u` | row | enable / unlock a user |
| `x` | `admin.audit` | export CSV with the current filters |
| `y` | row | copy id or invite link |

- **Collisions checked:** the apps' leader `Space` and `Space Space` are untouched; `g b` is the book switcher in the apps, here it means "Livros" (different context, no shared screen); `g l`, `g f` have no meaning in apps; `Space a` stays AI in apps and has no admin meaning. The legend line and `?` list only the keys valid in the current context. The palette lists every action with its key.
- **Dangerous actions** (`d`, bulk revoke, transfer, archive, erase, server-admin changes, signup mode `open`) **never run from a single key press**: they open the inline confirm (§7.2). `Enter` alone never confirms; the confirm needs the typed name or password. `Esc` always cancels. A confirm cannot be bound by a vimrc-style remap.
- All gestures reachable by mouse and touch; the keyboard layer is additive. Tab order and ARIA roles follow the list (`grid`), the focused row is `aria-selected`.
- Clients that ship vectors (web admin test, optional TUI/Apple stubs) pass `spec/vectors/keymap` for the `admin.*` contexts.

## 7. Security

1. **BFF stays.** The `lpa_` token (or `lps_` session) never reaches the browser; the browser holds only `__Host-lumi_admin` (HttpOnly, SameSite=Strict, at most 12 h). New pages go through `+page.server.ts` actions, never client-side `fetch` to `/admin/v1`.
2. **CSRF and Origin.** Every non-GET request is POST-form or fetch with the Origin check (`sameOrigin`), plus a per-session CSRF token in a hidden field for actions. CSP nonces and `Referrer-Policy: same-origin` stay; no inline script without nonce, no third-party origin (fonts and chart code bundled).
3. **Step-up confirmation.** Destructive or privilege actions (delete user/book/federation, erase, transfer, archive, server-admin toggle, bulk AI revoke, signup `open`, LGPD export) require `POST /confirmations {action, target}` first. For an `lps_` session the BFF asks the admin to **re-enter their password** and sends it with the request; for an `lpa_` session (CLI/automation) the typed target name is enough. The returned `code` (60 s, single use, bound to action and target and session) goes in `X-Lumi-Confirm` on the real call; missing or reused codes return `428 confirmation_required`. With enterprise MFA (SPEC-ENTERPRISE §13.4) an `lps_` session first steps up with `POST /admin/v1/step-up {password, method?, code?}` → `{expires_at}` (`401 invalid_credentials|mfa_required|invalid_code`; `409` for an `lpa_` token). Double confirmation for book and user delete additionally requires re-typing the slug or username.
4. **Rate limits.** Existing `ratelimit.go` per-IP limits on login stay; add per-actor limits: 30 mutations/min, 5 step-up failures/10 min (then the session is ended), 2 exports/min, 1 audit CSV/min. Limits return `429` with `Retry-After`.
5. **Audit.** Every mutation writes `audit_log` with `scope=admin`, actor, session id, target, old/new values for settings, and the confirmation id. Audit rows about LGPD erasure follow the existing erase path. The panel offers no way to edit or delete audit rows.
6. **Least content.** No endpoint returns note bodies, attachment bytes or message text; exports contain account and metadata only; logs and CSV never carry passwords, tokens or full IPs.
7. **Session hygiene.** Admin session 12 h fixed, idle timeout 30 min with a re-login that keeps the current route; sign-out revokes server-side; the last admin cannot be demoted or disabled; the panel shows the current admin sessions (`/tokens`) with revoke.
8. **Deploy.** The panel remains on its own tailnet host (`https://lumi-admin.taildfba5.ts.net`); `LUMI_ADMIN_ADDR` stays off the public listener. No change to the owner-accepted tailnet exposure.

## 8. Rollout waves

| Wave | Content | Gate |
|---|---|---|
| A0 | i18n scaffold (pt-BR/en), shared theme tokens, rail/shell, empty/error components | parity + hard-coded-copy tests green |
| A1 | Keyboard layer and vectors (`admin.*`), legend, `?`, palette, hint mode; inline confirm component | keymap vectors green; no action runs without confirm |
| A2 | Panel over existing routes: federation actions, invites, user detail, last access, book columns | no server change except response fields |
| A3 | Step-up (`/confirmations`, `428`), archive/transfer, admin invite create, AI view and revoke, audit export, `ai-policy` | server tests for the allowlist and audit rows |
| A4 | Dashboard and charts, `/health`, backup manifest, alerts | budget: dashboard chunk lazy, panel first load within PERF-BUDGETS web numbers |
| A5 | `server_settings` and editable policies, LGPD export and request log | migration is the next free number; `scripts/check-migrations.sh` |
| E3 | Enterprise pages (SPEC-ENTERPRISE §15.3): `organizacao`, `grupos`, `acesso`, `provedores`, `politicas`; keys `g o`, `g m`, `g x`, `g v`, `g p` (SPEC-KEYMAP §4.14) | needs the E1/E2 server routes; reuses A3 step-up and A5 `server_settings` (whoever merges first owns the migration) |

Each wave is shippable alone; the old pages keep working throughout.

## 9. Tests

- **Server:** table tests per new route for auth (`lpa_` and `lps_`, non-admin refused), audit row written, idempotency, `428` without step-up, bounds on settings, last-admin and self-action guards, CSV cap and headers, health with missing manifest (degraded, not 500), LGPD export excludes content, request log has no payload, rate limits. Integration (testcontainers): archive blocks writes over WS and REST; transfer; revoke-all AI tokens closes runs.
- **Panel:** `hooks.server.test.ts` extended (Origin, CSRF, CSP nonce on new pages), page-server actions with a mock admin API, the step-up flow, i18n parity and hard-coded-copy lint, keymap vectors, a11y checks (roles, focus, contrast in all 12 themes), headless Playwright on a mock API at mobile and desktop widths (no GUI launch), empty/error/loading snapshots.
- **Docs:** `server/docs/ADMIN.md` (pt-BR) gains each route in the same wave; CLAUDE.md summary is updated by the owner after merge.

## Owner decisions

Status 2026-12-06: the recommended options below are adopted as defaults until the owner reviews them.

1. **Step-up factor for `lps_` sessions.** Re-typed password (recommended: simple, no new infrastructure) versus TOTP or passkey (stronger, new enrolment flow, later wave).
2. **Archive before delete.** Require an archived book before delete (recommended: gives a reversible window and a 7-day cool-off) versus allowing immediate delete with double confirmation only.
3. **Admin-created invites.** Allow `POST /invites` from the panel (recommended: onboarding without a book membership) versus keeping invite creation inside books only and the panel read/revoke only.
4. **Signup mode editable at runtime.** Editable with a confirmation (recommended) versus env-only so opening signup needs a deploy.
5. **Backup visibility.** Read-only manifest written by the deploy job (recommended; panel never touches backups) versus the server triggering backups on demand from the panel.
6. **AI approvals in the panel.** Show-only (recommended: approver must see the diff in the book) versus allowing an admin to approve or reject from the panel.
7. **LGPD export scope.** Account and metadata only by default with owned-book archive as an explicit second step (recommended) versus always bundling owned books.
8. **`GET /users/{id}/devices`.** Drop it and group `GET /sessions?user=` client-side (recommended, 14 new endpoints) versus a dedicated route.
9. **Admin keymap prefix.** `g`-prefixed section jumps (recommended: matches vim and the explorer) versus `Space`-leader entries (`Space g …` was avoided because Space g is reserved by the git spec).
10. **Idle timeout.** 30 min idle logout on top of the 12 h cap (recommended) versus the 12 h cap alone.
