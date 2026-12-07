# Brief: Enterprise (organization, groups, access, SSO, federation v2, admin)

- Epic **LUMI-154** (children LUMI-155 to LUMI-165) and sealed books **LUMI-10**. Written 2026-12-07 by the PO.
- Read first: `CLAUDE.md`, `docs/SPEC-ADMIN.md`, `server/docs/ADMIN.md` (pt-BR), `docs/SPEC-LIVROS.md`, `docs/SPEC-LIVROS-SERVIDORES.md` (§4 people and access, §6 servers), `docs/SPEC-ESPELHO-SELADO.md` (§1 federation today, §A4 to A16 mirrors, Part B sealed, C3 decisions), `docs/SPEC-AI.md`, `SPEC.md` (capability vocabulary, roles tables), `docs/CRDT-CLIENT-PROTOCOL.md`, `docs/SPEC-KEYMAP.md`.
- Pillars in order: security/LGPD, performance, DX, scale, UX, UI, QA. Everything below that touches auth, access or federation needs a threat model and an Opus review before code.

## 1. Goal and the owner's words

> "mudança e melhoria no sistema de admin e controle, melhoria no sistema federativo (servidor <-> servidor), e controle de acessos, usuários, e mais sistema de login, como via Microsoft igual o Gitea, Portainer faz, podendo adicionar outros meios para login, e controle de grupos, e hierarquia, com controle de books, books pessoais, de grupos, acesso, pastas com segredo, books só de leitura para alguns… a ideia aqui é o lumi servir bem para empresas com diversos times… não só para gerenciamento de projetos quanto leitura, e o portal admin precisa entregar todo o controle disponível"

Make lumi usable by a company with many teams: one organization per server, groups and sub-groups, personal / group / organization books, access granted to groups, read-only access, restricted ("secret") folders, SSO (Microsoft Entra first, other providers addable), and an admin portal that exposes all of it. Federation between servers grows from per-book links to org-level trust.

## 2. Current state

Verified by reading code and specs (paths relative to the repo root).

| Area | What exists | Gap for enterprise |
|---|---|---|
| Identity, server | `server/internal/auth/{service,handlers,password,token,devicelink,bootstrap}.go`. Local username + password, bcrypt 12, 30-day session tokens (hashed), lockout after 10 failures, PKCE device links Mac app to TUI (`POST /api/auth/device-links`, `/redeem`, migration 0011). Signup by invite link. | No external IdP, no `external_identities`, no MFA, no org. |
| Access model | Per book only: `vault_members(vault_id, user_id, role_id)` and `vault_roles(capabilities JSONB)` (migration 0001). One choke point: `capguard.Require` over `Resolver.RoleForUser` (`server/internal/capguard/capguard.go`, `storage/pg/members.go:160`); mirror and agent clamps already live there. Seed roles Admin/Editor/Viewer/Commenter; capability vocabulary in `server/internal/domain/capability.go` and `SPEC.md` "Capability vocabulary". No-escalation checks in `members`, `roles`, `invites`. | No groups, no group grants, no org roles, no folder ACL, no personal/group/org book kind. SPEC-LIVROS-SERVIDORES §4 gap 4 explicitly says per-folder access is out of scope; this epic reverses it. |
| Admin API | `server/internal/admin/*`, `/admin/v1`, `lpa_` tokens (CLI) and `lps_` sessions (server_admin password login, 12 h). Users, sessions, vaults (list/get/members/delete), federations (list/get/revoke/pause/resume/resync), invites, tokens, audit. `docs/SPEC-ADMIN.md` waves A0 to A2 done, A3 to A5 open (step-up, archive/transfer, AI view, audit export, `/health`, `server_settings`, LGPD export and request log). | No groups, orgs, SSO, policies, access matrix. SPEC-ADMIN A3 to A5 overlap LUMI-163/164: coordinate, do not duplicate. |
| Admin panel | `web-client/admin` (SvelteKit BFF): `src/routes/(painel)/{usuarios,cofres,federacoes,convites,sessoes,tokens,auditoria}`, `entrar`, `lib/{nav.ts,i18n,keys,components}`, `hooks.server.ts`. i18n pt-BR/en and `admin.*` keymap vectors done. | New pages: Organização, Grupos, Acesso (matrix), Provedores de login, Políticas. |
| Federation | `server/internal/federation/*`: per-book links (`vault_federations`, home/follower/mirror), Ed25519 server keys, signed control state with members keyed `username@server-url`, per-link capability ceiling at home (`control.go:600`, `PeerCapabilities`), `NetPolicy` SSRF guard (`netguard.go`), revocation notice (`revoke.go`), operators via `LUMI_FEDERATION_OPERATORS`. Open gaps in SPEC-ESPELHO-SELADO §1.1 (G3: home trusts follower writes structurally for replica links). | Trust is per book and per invite; no org-level trust, no group mapping across servers, no per-link audit view, no key rotation. |
| Sealed books | Design only (Part B of SPEC-ESPELHO-SELADO, S0 to S7); owner decisions D1, D2, D3, D6 settled, rest provisional. LUMI-10 is p3. | Restricted folders must not contradict it (see decision 3). |
| web-client | `src/views/LoginView.svelte`, `src/components/vault-settings/{PeopleTab,RolesTab,InvitesTab,FederationTab}.svelte`, `VaultsView.svelte`, `HomeView.svelte`. | No SSO button, no access badge, no group info. |
| apple-client | `Sources/LumiKit/Accounts/AccountsStore.swift`, `Net/{LumiAPIClient,InviteMgmtDTOs}.swift`, `App/Sources/`. | Password login only; no read-only banner for group grants. |
| tui-client | `cmd_login.go`, `account/{accounts,tokens,client_vaults}.go`, `ui/` explorer. | No device-flow SSO; no access display. |
| spec / site | `spec/` vectors; `docs/SPEC-*.md`. Site is out of scope except one docs mention later. | New vectors for access resolution (see waves). |

Known traps found while reading: `members` has a federation-aware grant resolver (`SetGrantResolver`, `cmd/lumi-server/{main,admin}.go`) which must keep working; the `capguard` mirror clamp is the pattern to copy for ceilings; migrations are numbered by merge order, the next free number is `0019` today (others will claim it in parallel: rebase and renumber, run `scripts/check-migrations.sh`).

## 3. Scope: waves

Order is by dependency. Spec first. Each wave is shippable alone and keeps old behaviour for servers that configure nothing (single-user and small-team installs MUST keep working with zero new setup).

### E0. Spec (LUMI-155) - size M, Opus review REQUIRED (data model, auth, access)

New normative doc `docs/SPEC-ENTERPRISE.md` (English, house style, RFC 2119) containing:
- **Threat model first** (§1): assets, actors, trust boundaries, and for each of these a mitigation: IdP account takeover through email-claim linking, malicious or compromised IdP, group-claim escalation, org admin abusing access to read personal books, stolen admin session, confused deputy between group grants and agent tokens, folder ACL bypass (WS, `/changes`, `/diff`, search, graph, backlinks, transclusion, `ops`, SSE `vault.head`, federation frames, mirror, publish, exports, agent routes), SSRF through discovery/JWKS URLs, open redirect in callbacks, CSRF/login-CSRF/`state` fixation, token leakage in logs, replay of device codes, federation trust confusion across orgs, revocation lag.
- **Model**: one organization per server (`organizations`, a single row, optional); org roles (`owner`, `admin`, `member`, `guest`); groups with `parent_id` (depth cap 5, cycle check), `group_members` with role (`owner`, `maintainer`, `member`); book kinds `personal | group | org | standard`; **grants** `book_grants(vault_id, subject_kind user|group|org, subject_id, role_id)`; effective role = highest of direct membership and all group grants (inherited down the tree unless a grant is marked `no_inherit`), then intersected with **ceilings** (read-only book flag, archived, mirror, agent token, federation link, group "read-only" grant). No explicit deny rules in v1 except restricted-folder allow-lists. State precisely: who may create which kind of book, who owns a group book when its owner leaves, what happens to grants when a group is deleted or a user leaves a group (revocation takes effect on live WS within 5 s: `1008`/`4403` close and feed `vault.access`).
- **Org admin visibility (LGPD)**: org admins and server admins see metadata of personal books only (name, owner, size, counts, last activity), never content or member lists beyond the owner; no break-glass in v1. For group and org books an org admin may add themselves as member; the action is audited and notified to book admins.
- **Folder permissions and restricted folders**: ACL entries `(vault_id, path_prefix, subject, level none|read|write)`; a restricted folder is an allow-list (default none). Define enforcement on every surface listed above (denied notes are absent from manifests, `/notes`, `/changes`, search and graph; never a 403 that leaks existence; wiki-links to hidden notes render as unresolved). Define the CRDT/WS rule (per-note ticket check, `crdt_epoch` unaffected) and what a move into or out of a restricted folder does. State that this is server-enforced access control, **not** confidentiality against the server operator; operator-proof secrecy is a sealed book (LUMI-10, "restricted folder = sealed sub-keyring" is a later phase and the spec says how the ACL schema leaves room for it).
- **Authentication**: OIDC authorization code + PKCE, discovery, ID token validation (signature via JWKS, `iss`, `aud`, `exp`, `nonce`, `azp`), linking by `(issuer, sub)` only, email linking only when `email_verified` and the domain is allow-listed by the admin and the existing local account owner confirms with their password, GitHub OAuth variant (not OIDC: `/user` plus verified primary email), Entra specifics (tenant-specific issuer, `groups` overage via `_claim_names`, `tid` allow-list), Google `hd`, Keycloak/Authentik generic OIDC. Provider config in DB (`identity_providers`), client secret encrypted at rest with `LUMI_SECRET_KEY` (AES-256-GCM, key from env/file, rotation procedure), never returned by any API. JIT provisioning, username derivation and collision rules, group-claim mapping table `(provider, claim value) -> group`, sync on every login, removal of mappings revokes grants. Local password stays; admin may disable it (`password_login: enabled|disabled|admin_only`) only after at least one SSO login by an admin succeeded (anti lock-out) and a break-glass local admin stays possible via CLI.
- **Clients**: web redirect flow; Apple `ASWebAuthenticationSession` ending in the existing PKCE device-link redeem; TUI RFC 8628 style device flow (`POST /api/auth/device/code`, `/device/token`, user code on the web, single-use, 10 min, polling interval, rate limit); sessions issued after SSO are ordinary lumi sessions (`client` field).
- **MFA** (TOTP RFC 6238, WebAuthn/passkeys), org policy `mfa: off|optional|required|required_for_admins`, recovery codes, step-up for the admin panel reusing SPEC-ADMIN §7.3. SSO users inherit the IdP's MFA (policy may still require a lumi factor).
- **Federation v2** (see wave E6) and **audit/LGPD** (wave E7) sections.
- **SCIM 2.0** and **SAML**: out of scope, only reserved (route names, table columns) so they can be added without a rewrite.
- Open decisions section with recommended defaults and the three owner items of §4.

**Amend FIRST (same PR as the new doc, text only):** `SPEC.md` (capability vocabulary: add `folder.manage`, `book.kind`; roles tables; new tables), `docs/SPEC-LIVROS-SERVIDORES.md` §4 (gap 4 superseded; "Pessoas" tab gains groups), `docs/SPEC-ADMIN.md` (new §2 areas Org/Groups/Access/IdP/Policies, endpoint table §3, rollout §8; keep A3 to A5 wording consistent), `docs/CRDT-CLIENT-PROTOCOL.md` (new close code and error for folder denial, filtered manifest rule, status table row), `docs/SPEC-ESPELHO-SELADO.md` (B-part note on restricted folders and sealed; A4/A16 on org trust), `docs/SPEC-AI.md` (agent token scope is intersected with group grants and folder ACLs; agents never reach restricted folders unless the token owner can), `docs/SPEC-KEYMAP.md` (admin keys for new pages, with `spec/vectors/keymap`).

Deliverables also: `spec/vectors/access/` (JSON cases: group tree + grants + ceilings + folder ACL -> effective role and visible paths; `sso/` claim-mapping and linking cases; `device-flow/` state machine cases) so server and clients share them. Vectors land in the spec PR; `scripts/sync-spec.sh` consumers pick them up later.

**Acceptance:** spec merged with an Opus review note listing resolved findings; every threat has a mitigation and a test name; vectors validate with the existing spec tooling; no code changes.

### E1. Organization, groups, access model (LUMI-159, LUMI-160) - size L, depends on E0

- **Server:** migrations (next free numbers): `organizations`, `org_members`, `groups`, `group_members`, `book_grants`, `vaults.kind`, `vaults.read_only_default`; `internal/orgs` and `internal/groups` packages (services + handlers); extend `capguard.Resolver` implementation (`storage/pg/members.go` and the federation-aware resolver) so `RoleForUser` computes the effective role from direct membership plus group grants through a cached, invalidated closure (budget: resolver p99 under 1 ms warm, cache keyed by user, invalidated on group/grant change through the feed); `GET /api/vaults` and `GET /api/vaults/:vault` gain `access: {level, via: [direct|group:<id>|org], read_only: bool}`; user routes: `GET/POST /api/groups`, `GET /api/me/groups`, `POST /api/vaults` accepts `kind` and `group_id`; book grants routes under `/api/vaults/:vault/grants` (capability `members.manage`); close live sockets on revocation; audit rows for every change. Personal books: created per user, invisible to org admins beyond metadata (enforced in admin handlers, tested).
- **Admin API:** `/admin/v1/org`, `/groups` (+members, tree), `/users/{id}/groups`, `/vaults/{id}/grants`, `/access/matrix?user=|group=|vault=` (who can do what and why, no content).
- **Tests:** table tests of the resolver against `spec/vectors/access`, escalation tests (no-escalation across groups: a group maintainer cannot grant above their own effective role), cycle and depth tests, admin cannot read personal book (REST and WS), revocation closes WS within 5 s (integration), seed roles unchanged for servers without an org, agent token intersection.
- **Acceptance:** a server with no organization behaves byte-identically (golden route tests); a user in a sub-group of a group granted Editor on a book edits it; the same user via a read-only grant gets WS `4403 read_only` and REST `403`; deleting the group removes access and closes sockets; `/access/matrix` answers within 300 ms for 5 000 users.

### E2. SSO (OIDC) and provisioning (LUMI-156, LUMI-157) - size L, depends on E0, soft on E1 (group mapping needs groups)

- **Server:** migration `identity_providers`, `external_identities`, `sso_states` (short-lived, single use), `device_codes`; `internal/sso` (discovery, JWKS cache with refresh and strict alg allow-list RS256/ES256, no `none`), providers: generic OIDC (Keycloak, Authentik, Google, Entra via tenant issuer) plus a GitHub OAuth adapter; routes `GET /api/auth/sso/providers` (public list: id, name, kind, no secrets), `GET /api/auth/sso/:id/start` (PKCE, `state`, `nonce`, redirect allow-list), `GET /api/auth/sso/:id/callback`, link/unlink for logged-in users, device flow routes; all outbound fetches through a `NetPolicy`-style SSRF guard (reuse `federation/netguard.go` patterns; discovery hosts must be https and public unless admin lists CIDRs); JIT provisioning, group-claim mapping, Entra overage handling via Graph with the app token, "disabled in IdP" detection on refresh is NOT assumed (sessions follow lumi TTL; document); login audit rows (`auth.sso.login`, provider, no tokens). Config by admin API only (no env sprawl); `LUMI_SECRET_KEY` required before any provider can be saved.
- **Tests:** ID token validation vectors (wrong aud, iss, expired, nonce replay, alg none, key rotation), account takeover test (unverified email, same email different `sub`, domain not allow-listed), login CSRF (state mismatch), open-redirect, SSRF (169.254.169.254, private CIDR, redirect to private), secret never in any response or log, device code replay and brute force limits, a fake IdP (in-process OIDC provider) for integration tests; no real network.
- **Acceptance:** with a fake Entra-like IdP a new user logs in on web, gets an account and the mapped groups; second login with changed group claim updates grants; password login can be disabled by an admin only after the safeguards in E0; TUI `lumi login --sso <server>` shows a user code and completes.

### E3. Admin portal: full control (LUMI-163) - size L, depends on E1 and E2 APIs (page scaffolds can start from mocks)

- **Panel (`web-client/admin`):** pages under `(painel)/`: `organizacao`, `grupos` (tree with drag to re-parent, members, grants), `acesso` (matrix: users x books with effective role and the reason chain, filter, export CSV), `provedores` (add/edit/test provider, claim mapping table, enable/disable, "Testar login" dry run), `politicas` (password login, MFA, signup mode, session TTL, domain allow-list; builds on SPEC-ADMIN §3.9 `server_settings`), plus book pages gaining kind, grants and archive/transfer. All pt-BR/en, `admin.*` keymap additions with vectors, step-up for destructive and privilege actions (SPEC-ADMIN §7.3), BFF-only fetches, CSP nonces, no secret ever rendered (shows "definido" only).
- **Server:** the SPEC-ADMIN A3 to A5 items that these pages need (step-up `/confirmations`, `server_settings`) are built here or by the admin agent already on them: check `git log` first, do not duplicate.
- **Acceptance:** every endpoint of E1/E2 reachable from a page; keyboard-only run through each page (`g o` org, `g g` groups, `g x` access, `g s` providers, `g p` policies; verify collisions in SPEC-KEYMAP); Reduce Motion respected; hooks tests cover new routes; Playwright headless at 390 and 1280 px against a mock API.

### E4. Second factor and passkeys (LUMI-158) - size M, depends on E0; Opus review of the server part

TOTP enrolment/verification (30 s step, one-time use window, replay cache, 10 recovery codes hashed), WebAuthn registration/assertion (`go-webauthn` or equivalent, RP ID per origin, user verification required for admin), policy enforcement at login and for admin step-up. Clients: web (settings), Apple (AuthenticationServices passkeys), TUI (TOTP prompt; WebAuthn not supported in TUI, documented, so a required-WebAuthn policy must allow TOTP as TUI fallback). Tests: RFC 6238 vectors, brute-force lockout, recovery code single use, policy matrix.

### E5. Folder permissions and restricted folders (LUMI-161, ties to LUMI-10) - size L, depends on E1; Opus review REQUIRED

Server-enforced ACL per E0 §folders: `folder_acl` table, enforcement in one `notes` visibility filter used by manifest, notes list, `/changes`, `/diff`, `/content`, search, graph, ops planner inputs (`/ops`, `/outline`, `/structure`), WS ticket mint and join, SSE (`vault.head` stays book-level but never carries paths), federation frames (home filters per link, like publish scope), mirror, publish, attachments (`/files/*path`), export, agent routes. Clients: hide denied paths, show a lock badge on restricted folders for allowed users, explain "sem acesso" without confirming existence. Web explorer, Apple and TUI explorers, Properties of a folder (`Space` actions per SPEC-KEYMAP; reuse the explorer context menu). Tests: a surface-by-surface leak matrix test (fixture book with a restricted folder, a non-member of the folder calls every route and WS and gets nothing, including timing-neutral 404s), move into/out, rename of a restricted folder, link/transclusion to hidden notes, search snippets, backlinks counts.

### E6. Federation v2 (LUMI-162) - size L, depends on E0, E1; Opus review REQUIRED

Org-level trust: `trusted_servers` (server key, URL, org name, trust level, allowed domains of users, capability ceiling, expiry), pinned key rotation with overlap window, org admin approves a peer once and book owners then federate without per-book operator rights (`LUMI_FEDERATION_OPERATORS` stays as fallback), group mapping across servers (`group@server` subjects in grants, signed in the control state), instant revocation (revoke notice, kill live relay sessions, mark severed, audit), per-link audit and health in admin (counts, last frames, denied frames by cause), close G3 for replica links (home checks capability per inbound frame, not only mirrors). Tests: two-server testcontainers suite extended (group grant crosses, revoked peer cut within 5 s, key rotation, forged control state, replay), `make test-integration`.

### E7. Audit and LGPD (LUMI-164) - size M, depends on E1; shares SPEC-ADMIN A5

Retention policy (`audit_retention_days`, scheduled prune that writes a summary row), audit export (CSV and NDJSON, SIEM friendly, audited itself), access reports ("who had access to book X on date Y" from grant history, needs `book_grants_history`), per-user data export and erase through the SPEC-ADMIN §2.9 request log, SSO identities included in export and erase, consent ledger for provider sign-in. No content in any export by default.

### E8. Clients (LUMI-165, plus SSO UI of LUMI-156) - size M per client, depends on E1 (`access` payload) and E2

- **web-client:** SSO buttons on `LoginView` (providers from the public list, "Entrar com ..."), access chip and read-only seal in the book chip and `PeopleTab` ("via grupo Engenharia"), group books section on `HomeView`, restricted folder lock in the explorer, "Pessoas" tab gains groups; account settings: linked identities, MFA. Shell budget: `shell.js` stays at or under 180.4 KB, everything new in lazy chunks.
- **apple-client:** SSO sign-in with `ASWebAuthenticationSession`, same UI pieces, L10n catalogs (pt-BR, en).
- **tui-client:** `lumi login --sso`, device flow screen, `lumi vaults` shows access level, read-only seal in the explorer, i18n lint allow-list updates, goldens.
- **Acceptance:** same keymap everywhere, no new global key without a SPEC-KEYMAP change, Reduce Motion off-switch, pt-BR and en parity tests green, goldens regenerated with `go test ./ui -update`.

### Later (not scheduled)
SAML 2.0, SCIM 2.0 provisioning, per-folder sealed keys, multi-organization servers, domain-verified auto-join, IP allow-lists per org.

### Dependency graph
E0 -> E1 -> (E3, E5, E6, E7, E8-access). E0 -> E2 -> (E3 providers, E8-sso). E0 -> E4. E5 needs the ACL decisions in E0 and should land before any sealed work (LUMI-10) touches paths. Cross-brief: the apple/web/TUI **projects**, **settings** and **books/servers** briefs touch the same Pessoas tab and the book switcher; the owner of those files merges first, E8 rebases. SPEC-ADMIN A3 to A5 (admin brief) shares `server_settings` and step-up: whoever merges first owns the migration.

## 4. Decisions

Adopted by default (the owner may change later):
1. SSO providers: OIDC generic first (Entra ID, Google, Keycloak, Authentik) plus GitHub OAuth adapter; SAML and SCIM later.
2. Local password remains; admin can disable it once an SSO admin exists and CLI break-glass stays.
3. Linking by `(issuer, sub)`; email linking only with verified email, allow-listed domain and password confirmation.
4. Group nesting depth 5; effective role is the highest grant, then ceilings; no deny rules except restricted-folder allow-lists.
5. Org roles `owner/admin/member/guest`; org admin can manage users, groups and settings but not read book content.
6. Panel login by SSO is allowed only for users already marked `server_admin`; no claim-based escalation to `server_admin`.
7. Device flow for TUI: lumi's own RFC 8628 style endpoints, not the IdP's, so one implementation works for every provider.
8. MFA policy values `off|optional|required|required_for_admins`; TOTP + WebAuthn, TUI uses TOTP.
9. Provider secrets encrypted with `LUMI_SECRET_KEY`; saving a provider without the key is refused.
10. Federation v2 keeps per-book links; org trust is an additional, optional layer; `LUMI_FEDERATION_OPERATORS` remains.
11. Audit retention default 365 days, configurable 30 to 3650; export is audited.
12. Tailscale-only production: browser redirects to the IdP work on the tailnet; the server needs outbound HTTPS to the IdP (discovery, JWKS, token endpoint). Callback URL is `https://lumi-api.taildfba5.ts.net/api/auth/sso/<id>/callback`; document it in `deploy/README.md` (pt-BR). No production change is required by this brief.

**Owner (hard to reverse, surface these three):**
- **O1. Tenancy:** one organization per server (recommended; simple schema, matches self-hosting, federation covers multi-company) versus multi-tenant servers (every table gets `org_id`; very costly to retrofit).
- **O2. Personal books and org admins:** metadata only, no break-glass in v1 (recommended, LGPD and trust) versus an audited break-glass grant for legal holds.
- **O3. Meaning of "pastas com segredo":** server-enforced ACL now (recommended; works with search, sync and federation, but the server operator can still read) with operator-proof secrecy only through sealed books later, versus waiting for sealed books and shipping no folder permissions until LUMI-10 is built.

## 5. Risks and gotchas

- **Lock-out:** disabling password login or enforcing MFA without a working admin path. Safeguards in E0; test the CLI break-glass.
- **Access leaks:** every surface that lists or searches notes must go through the single visibility filter; add a lint-style test that fails when a new route reads notes without it.
- **Resolver cost:** `RoleForUser` is on every request and WS join; cache, invalidate via feed, benchmark against `docs/PERF-BUDGETS.md` server live path numbers.
- **Parallel work:** the apple KeyRouter vs `.onKeyPress` double handling bug (apple `7eb6b4a`): new Mac key handling goes through KeyRouter only. Web `shell.js` budget 180.4 KB. Migration numbers collide: rebase, renumber, run `scripts/check-migrations.sh`.
- **Secrets:** never log tokens, codes, `state`, client secrets; redact in audit; tests assert it.
- **Server cgo tests:** `GOTOOLCHAIN=go1.26.11`, libyrs stripped (CLAUDE.md "Local tooling"); worktrees need `internal/crdt/{lib,include}` copied.
- **Process:** commit through `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh` (no git, CI or release time Mon-Fri 08-19 or 01-07); never add Co-Authored-By or any Claude attribution; submodules push to **both** remotes (`origin` with `git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main`, and `gitea`), umbrella to origin only; push right after each commit; bump submodule pointers after merging; never launch GUI apps (no `open`, no osascript), use offscreen renders or headless Playwright; disk is low: delete DerivedData, `.build`, temp worktrees, node_modules copies after use; Docker only through colima with the temp `DOCKER_CONFIG`.
- **Docs language:** specs and code in English; `server/docs/ADMIN.md` and `deploy/README.md` pt-BR.

## 6. Agent prompts

Common footer for every prompt: "Conventional commits with module scope, for example `feat(server, groups): ...`. No Co-Authored-By or any Claude attribution. Commit with the safe-commit script, push immediately (submodules to origin and gitea, umbrella to origin only). Do not launch GUI apps. Report in under 150 words: what shipped, commit hashes, test results, open questions, anything the next wave must know."

### P0. Spec agent (E0)
```
You are the spec author for lumi's enterprise epic (LUMI-154, LUMI-155). Read CLAUDE.md, docs/briefs/enterprise.md (your wave E0 is the contract), docs/SPEC-ADMIN.md, docs/SPEC-LIVROS-SERVIDORES.md, docs/SPEC-ESPELHO-SELADO.md (§1, A4, A16, Part B, C3), docs/SPEC-AI.md, SPEC.md, docs/CRDT-CLIENT-PROTOCOL.md, and the code under server/internal/{capguard,members,roles,invites,auth,federation,admin} to ground every statement. Write docs/SPEC-ENTERPRISE.md in English, normative, RFC 2119, house style, threat model FIRST. Cover: organization, groups with nesting, book kinds, grants and effective-role algorithm with ceilings, org admin visibility rules, folder ACL and enforcement on every read/sync surface, OIDC+GitHub auth with exact validation rules and account-linking rules, provisioning and group-claim mapping, device flow, MFA, federation v2, audit/LGPD, reserved SAML/SCIM, tables and migrations (names only, numbers assigned at merge), and rollout waves. Amend the documents named in the brief (SPEC.md, SPEC-LIVROS-SERVIDORES §4, SPEC-ADMIN, CRDT protocol, SPEC-ESPELHO-SELADO, SPEC-AI, SPEC-KEYMAP) in the same change, text only. Add conformance vectors under spec/vectors/{access,sso,device-flow} (a lumi-spec submodule change: push to both remotes). Do not write product code. Do not edit anything else. When done, request an Opus review (spawn a reviewer agent with model opus and give it only the files, not your conclusions), fix every finding, and list the resolved findings at the end of the spec. Surface at most the three owner decisions O1 to O3 from the brief; adopt the recommended defaults for everything else. Commit docs and spec separately with `docs(monorepo): spec: enterprise` and `feat(spec, access): ...`. [common footer]
```

### P1. Server: org, groups, access (E1)
```
You implement wave E1 of the enterprise epic (LUMI-159, LUMI-160) in server/ (Go). Prerequisite: docs/SPEC-ENTERPRISE.md is merged; read it, docs/briefs/enterprise.md, server/internal/{capguard,members,roles,vaults,feed,wsync,admin,storage/pg}. Build migrations (next free numbers, run scripts/check-migrations.sh, up and down), packages internal/orgs and internal/groups, the effective-role resolver behind capguard.Resolver (direct membership + group grants through a cached closure invalidated on change, keep the federation-aware SetGrantResolver path working), the `access` object on vault payloads, grants routes, book kinds, personal-book metadata-only visibility for admins, live socket close and `vault.access` feed events on revocation, and the /admin/v1 org, groups, grants and access/matrix routes with audit rows. A server without an organization must behave identically (add golden route tests). Tests are mandatory: spec/vectors/access cases, escalation and cycle/depth tests, admin-cannot-read-personal-book over REST and WS, revocation within 5 s, resolver benchmark. Use GOTOOLCHAIN=go1.26.11 (see CLAUDE.md Local tooling). Update server/docs/ADMIN.md (pt-BR) for every new admin route. [common footer]
```

### P2. Server: SSO and provisioning (E2)
```
You implement wave E2 (LUMI-156, LUMI-157) in server/. Read docs/SPEC-ENTERPRISE.md auth sections (authoritative), docs/briefs/enterprise.md, server/internal/{auth,admin,federation/netguard.go,favicons}. Build migrations identity_providers, external_identities, sso_states, device_codes; package internal/sso with generic OIDC (discovery, JWKS cache, RS256/ES256 only, strict iss/aud/exp/nonce/azp), a GitHub OAuth adapter, PKCE and single-use state, redirect allow-list, SSRF-guarded outbound HTTP, secret encryption with LUMI_SECRET_KEY (refuse to save a provider without it, never return or log a secret), JIT provisioning, group-claim mapping, Entra groups overage, link/unlink, the lumi device flow (POST /api/auth/device/code, /device/token, approval on the web) and /admin/v1 provider CRUD + test-login. Local password stays; add the `password_login` policy with the lock-out safeguards. Tests: in-process fake IdP, token-validation negatives (wrong aud/iss/exp, replayed nonce, alg none, rotated keys), account-takeover cases, login CSRF, open redirect, SSRF, device-code replay and brute force, secrets absent from responses and logs. No real network in tests. Update server/docs/ADMIN.md (pt-BR) and deploy/README.md (pt-BR) with the Tailscale callback URL note. [common footer]
```

### P3. Admin portal (E3)
```
You implement wave E3 (LUMI-163) in web-client/admin (SvelteKit BFF). Read docs/SPEC-ADMIN.md, docs/SPEC-ENTERPRISE.md, docs/SPEC-KEYMAP.md, docs/DESIGN-LANGUAGE.md, docs/briefs/enterprise.md and the existing routes, lib/nav.ts, lib/i18n, lib/keys, hooks.server.ts. Add pages under (painel)/: organizacao, grupos (tree, members, grants), acesso (users x books matrix with reason chains and CSV export), provedores (provider CRUD, claim-mapping table, test login), politicas (password login, MFA, signup, session TTL, domain allow-list), and extend book pages with kind and grants. BFF only, CSRF and Origin checks, CSP nonces, step-up confirm for destructive/privilege actions, secrets shown only as "definido". pt-BR and en catalogs with parity and hard-coded-copy tests, `admin.*` keymap additions plus vectors in spec/vectors/keymap (check collisions in SPEC-KEYMAP; update it together), keyboard-only operable, Reduce Motion, mobile layouts. Until the server routes land, develop against the mock admin API used by existing tests; then switch. Tests: hooks tests for new routes, page-server action tests, headless Playwright at 390 and 1280 px (never open a browser GUI). Run npm test, npm run check, npm run build in web-client/admin. [common footer]
```

### P4. Server: folder ACL (E5)
```
You implement wave E5 (LUMI-161) in server/. Read docs/SPEC-ENTERPRISE.md folder sections, docs/CRDT-CLIENT-PROTOCOL.md amendments, docs/briefs/enterprise.md, and every surface that exposes notes: server/internal/{notes,wsync,feed,federation,publish,files,agent,specops} and the ops executor. Build the folder_acl table and ONE visibility filter that every read, list, search, graph, backlink, transclusion, /changes, /diff, /content, /ops, /outline, /structure, ws-ticket/WS join, files, export, federation, mirror, publish and agent route uses; denied notes are absent, never 403-with-existence-leak. Handle moves in and out, folder rename, deleting a restricted folder. Add a leak-matrix test: a fixture book with a restricted folder and a user without access calling every route and a WS and receiving nothing; add a test that fails when a route reading notes bypasses the filter. Preserve crdt_epoch rules. Add admin API routes for folder ACLs. Opus review of the diff before merging. [common footer]
```

### P5. Server: federation v2 (E6)
```
You implement wave E6 (LUMI-162) in server/internal/federation and admin. Read docs/SPEC-ENTERPRISE.md federation v2, docs/SPEC-ESPELHO-SELADO.md §1 and A4 to A16, docs/SPEC-LIVROS-SERVIDORES.md §6, and federation/{control,revoke,netguard,relay,peerauth}.go. Build trusted_servers (pinned key, URL, org, ceiling, allowed user domains, expiry), key rotation with an overlap window, org-admin approval of peers, group@server subjects in signed control state, per-frame capability checks at home for replica links (closes G3), instant revocation that kills live relay sessions within 5 s, per-link audit and health, and the /admin/v1 routes. LUMI_FEDERATION_OPERATORS keeps working. Extend the two-server testcontainers suite (group grant crossing, revoked peer cut, key rotation, forged and replayed control state). Opus review required before merge. [common footer]
```

### P6. Clients (E8, one agent each: web-client, apple-client, tui-client)
```
You implement wave E8 and the SSO UI (LUMI-165, LUMI-156 client side) in <CLIENT> (web-client | apple-client | tui-client). Read docs/briefs/enterprise.md wave E8, docs/SPEC-ENTERPRISE.md client sections, docs/SPEC-KEYMAP.md, docs/DESIGN-LANGUAGE.md, docs/PERF-BUDGETS.md and the existing login, accounts and people/members code listed in the brief. Build: SSO sign-in (web redirect; Apple ASWebAuthenticationSession ending in the PKCE redeem; TUI `lumi login --sso` device flow), providers from the public list, access chip and read-only seal ("via grupo ..."), group books on Início, restricted-folder lock in the explorer with a no-leak "sem acesso" state, groups in the Pessoas tab, linked identities and MFA enrolment in settings. Same keys across clients; any new key updates SPEC-KEYMAP and vectors. Keyboard-first, mouse-friendly, Reduce Motion, pt-BR and en parity (client-specific lint rules: web catalogs + hardcoded-copy test, Apple L10n String Catalogs, TUI i18n + ui/i18n_lint_test.go). Web: shell.js at most 180.4 KB, lazy chunks. Apple: only KeyRouter handles keys on Mac (apple 7eb6b4a). Tests per client (vitest / swift test / go test ./... && go vet ./..., goldens with -update); offscreen renders only; clean DerivedData and .build afterwards. Start only after the server access payload and SSO routes are merged; until then use fixtures from spec/vectors. [common footer]
```

### P7. Server: MFA (E4) and audit/LGPD (E7)
```
You implement waves E4 and E7 (LUMI-158, LUMI-164) in server/ and the matching admin pages. Read docs/SPEC-ENTERPRISE.md MFA and audit sections, docs/SPEC-ADMIN.md §2.6 and §2.9 and §7.3, and server/internal/{auth,admin,audit,users}. E4: TOTP (RFC 6238 vectors, replay cache, recovery codes hashed, brute-force lockout), WebAuthn registration/assertion, MFA policy enforcement at login and admin step-up. E7: retention policy with a scheduled prune that leaves a summary row, audit export CSV/NDJSON (audited, capped), grant history table and "who had access on date X" report, per-user export/erase with request log including SSO identities. Reuse the SPEC-ADMIN A3 to A5 work if already merged (check git log); never duplicate server_settings or step-up. Tests with spec vectors, policy matrix, export contains no note content. Opus review for E4 before merge. Update server/docs/ADMIN.md (pt-BR). [common footer]
```

## 7. Rough sizes

| Wave | Size | Notes |
|---|---|---|
| E0 spec + Opus review | M | gate for everything else |
| E1 org/groups/access | L | resolver and cache are the risk |
| E2 SSO + provisioning | L | many provider quirks, fake IdP harness |
| E3 admin portal | L | pages parallelise once APIs exist |
| E4 MFA/passkeys | M | |
| E5 folder ACL | L | widest blast radius, leak matrix |
| E6 federation v2 | L | Opus review |
| E7 audit/LGPD | M | shares SPEC-ADMIN A5 |
| E8 clients | M each (3) | after E1/E2 payloads |

Suggested budget order: E0, then E1 and E2 in parallel, then E3 and E8, then E5 and E4, then E6 and E7.
