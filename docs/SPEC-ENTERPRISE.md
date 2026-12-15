# lumi for companies: organization, groups, access, SSO, federation v2

- Status: **normative** for `lumi-server`, `web-client` (app and `admin/`), `apple-client` and `tui-client` once each wave below lands. Written 2026-12-14 for wave E0 of the enterprise epic (LUMI-154, LUMI-155) from `docs/briefs/enterprise.md`. Nothing here is implemented yet; the status table is §20.
- Builds on `SPEC.md` (data model, capability vocabulary, auth), `docs/SPEC-ADMIN.md` (admin API, panel, step-up §7.3, `server_settings` §3.9), `docs/SPEC-LIVROS.md` (feed, `/changes`), `docs/SPEC-LIVROS-SERVIDORES.md` (§4 people and access, §6 servers), `docs/SPEC-ESPELHO-SELADO.md` (federation §1, mirrors Part A, sealed books Part B), `docs/SPEC-AI.md` (agent tokens), `docs/CRDT-CLIENT-PROTOCOL.md` (tickets, close codes, lineage) and `docs/SPEC-KEYMAP.md`. Where this document and the CRDT protocol disagree about sockets or lineage, the CRDT protocol wins and this document is the bug.
- Grounded in `server/internal/{capguard,members,roles,invites,auth,federation,admin,domain,wsync,feed,notes}` and `server/migrations/0001…0019` as of 2026-12-14.
- Keywords MUST / MUST NOT / SHOULD / MAY follow RFC 2119. "Book" (UI) = "vault" (code, API, DB).
- Pillars, in order: security/LGPD, performance, DX, scale, UX, UI, QA.
- Conformance vectors: `spec/vectors/access` (effective role, folder visibility, group tree, grants), `spec/vectors/sso` (claim validation, linking, username derivation, group mapping), `spec/vectors/device-flow` (state machine). Go reference: `spec/go/access`, `spec/go/sso`, `spec/go/deviceflow` (stdlib only, run by `cd spec/go && go test ./...`).

---

## 0. TL;DR

1. **One organization per server, optional.** A server with no organization behaves exactly as today. Creating the organization is the opt-in for groups, group and organization books, SSO policies and org trust (§3, §19).
2. **Groups nest up to 5 levels.** A grant to a group reaches its sub-groups unless the grant says `no_inherit`. Group membership roles are `owner`, `maintainer`, `member` (§4).
3. **Effective capabilities = the union of every applicable role, then ceilings.** Direct membership, group grants, the organization grant and the owning group's owners are unioned; then archive, read-only book, mirror, federation link and agent ceilings intersect. There are no deny rules except restricted folders (§6).
4. **Restricted folders are an allow-list enforced by the server on every surface.** A hidden note is absent everywhere: lists, `/changes`, search, indexes, tickets, federation frames, exports. A hidden note answers exactly like a note that does not exist. This is access control, **not** secrecy from the operator; that is sealed books (§8).
5. **Admins manage, they do not read.** Org admins and server admins see personal books as metadata only. No break-glass in v1. Adding oneself to a group or org book is audited and announced to the book's admins (§7).
6. **SSO is OIDC (code + PKCE) plus a GitHub OAuth adapter.** Accounts link by `(issuer, sub)` only. Email linking needs a verified email, an allow-listed domain **and** the local account's password. Claims never make anyone `server_admin` or a group manager (§9, §10).
7. **The TUI signs in with lumi's own device flow**, approved in the browser, so it works with every provider and every MFA factor (§11).
8. **Nobody gets locked out.** Password login can be turned off only from a working SSO admin session; MFA enforcement starts with enrolment, never a refusal; the CLI on the host can always restore access (§12, §13).

---

## 1. Threat model

### 1.1 Assets

| Id | Asset |
|---|---|
| A1 | Note content, attachments and CRDT history of every book |
| A2 | Note metadata: paths, titles, ids, folder names, tags, issue keys, dates |
| A3 | Who belongs where: org roles, groups, memberships, grants, folder rules |
| A4 | Credentials: passwords, lumi sessions (`X-Lumi-Token`), `lps_`/`lpa_`/`lpk_`/`lpc_` tokens, device codes, TOTP secrets, WebAuthn keys, recovery codes |
| A5 | IdP secrets: OIDC client secrets, `LUMI_SECRET_KEY`, the server's Ed25519 federation key |
| A6 | Audit trail and access history (integrity and completeness) |
| A7 | Availability of sign-in for admins (lock-out is an outage) |

### 1.2 Actors

| Actor | Can |
|---|---|
| Member | Use lumi within their effective capabilities. |
| Group maintainer / owner | Manage a group's membership; owners hold Admin on the group's books (§6.3). |
| Org admin / owner | Manage users, groups, org books and org settings through `/api/org/*` (§3.3). |
| Server admin (`users.server_admin`) | Everything in the admin API (`/admin/v1`), providers, policies, trust. Never content (SPEC-ADMIN §4). |
| Host operator | Shell on the host: reads the database, the disk, the env. Trusted for plaintext books (SPEC.md "Threat model summary"). |
| External attacker | Network access to the public API, can register IdP accounts at public providers, can phish users. |
| IdP (honest, compromised, malicious) | Signs ID tokens for its issuer; controls claims (`email`, `groups`, `amr`). |
| Agent (`lpk_`) | Acts as its owner within SPEC-AI §3. |
| Peer server | Federates books; holds what home sends it. |

### 1.3 Trust boundaries

B1 browser/app ↔ public API; B2 panel browser ↔ BFF ↔ admin API; B3 server ↔ IdP (outbound HTTPS: discovery, JWKS, token, userinfo, Graph, GitHub API); B4 server ↔ peer server (federation relay and control plane); B5 server process ↔ Postgres and disk (operator side); B6 agent harness ↔ public API.

### 1.4 Threats, mitigations and tests

Every row is normative: the mitigation is a MUST and the named test MUST exist in the wave that ships the feature (test names are Go test names in `lumi-server` unless prefixed with a client). Server tests that use an IdP use the in-process fake IdP (§9.9); no test touches the network.

| # | Threat | Mitigation | Test (wave) |
|---|---|---|---|
| T1 | **IdP account takeover through email linking**: an attacker with an IdP account carrying the victim's email signs in and inherits the victim's local account. | Link by `(issuer, sub)` only (§10.1). Email only *offers* a link, and only when `email_verified` is the JSON boolean `true`, the domain is on the provider's allow-list, and the person then proves the **local account's password** (plus its second factor). `preferred_username`, `name`, `upn` and unverified `email` never link. | `TestSSO_EmailClaimNeverLinksWithoutPassword`, `TestSSO_UnverifiedEmailNoOffer`, `TestSSO_DomainNotAllowlistedNoOffer`, `TestSSO_SameEmailDifferentSubIsNewIdentity` (E2); vectors `sso/linking.json` |
| T2 | **Malicious or compromised IdP** mints tokens for any `sub`, or claims arbitrary groups. | The IdP is trusted only for its own issuer. Claims never set `server_admin`, org `owner`/`admin`, or group `owner`/`maintainer` (§10.4). An IdP-managed group shows its source and a grant of a managing role (`members.*`, `roles.*`, `vault.*`, `folder.manage`, `*`) to such a group needs step-up and is flagged. Disabling a provider ends all its sessions, derived ones included (§9.8). Multi-tenant Entra is refused unless the tenant id is allow-listed (§9.6). JIT needs a restriction (§9.1). Panel SSO is opt-in per provider and never trusts the IdP's MFA for server admins (§9.10). | `TestSSO_ClaimsNeverGrantServerAdmin`, `TestGroups_IdPMappingOnlyMemberRole`, `TestGrants_ManagingRoleToIdPGroupNeedsStepUp`, `TestSSO_DisableProviderEndsSessions`, `TestSSO_EntraTenantNotAllowlisted`, `TestPanelSSO_IgnoresIdPMFAForAdmins`, `TestSSO_JITNeedsRestriction` (E1/E2) |
| T3 | **Group-claim escalation**: a user edits a self-service IdP attribute (or a group name) to match a mapping. | Mappings match the exact claim value; Entra mappings use group **object ids**, never display names (§10.4). Values are compared byte-for-byte, case-sensitive. Only the configured claim is read; the `groups` overage is resolved through Graph with the app's own token, never from a URL inside the token (§9.6). | `TestSSO_GroupMappingExactValue`, `TestSSO_OverageIgnoresClaimSourcesURL`; vectors `sso/mapping.json` (E2) |
| T4 | **Org admin reads personal books** (curiosity, coercion, LGPD), directly or by taking over the owner's account (admin password set, identity pre-link, MFA reset), or through note titles and paths in the admin audit. | Personal books expose only metadata to org and server admins (§7). No route lets any admin join, read, export, copy, transfer, federate or set `ai_policy` on a personal book. No break-glass in v1 (O2). Admin credential actions are visible to the user: a pre-link stays pending until the user confirms it from their own session, and every admin password set, pre-link or MFA reset ends the user's sessions and notifies them (§7.4; residual R8). Admin audit responses and exports carry no note titles, paths or ids (§7.1). | `TestAdmin_PersonalBookMetadataOnly` (REST), `TestWS_AdminCannotJoinPersonalBook`, `TestOrg_SelfAddRefusedOnPersonal`, `TestAdmin_AuditPayloadHasNoPaths` (E1); `TestAdmin_PrelinkNeedsUserConfirm`, `TestAdmin_CredentialResetNotifiesUser` (E2/E4) |
| T5 | **Org admin quietly joins a group or org book**, directly or by adding themselves to a group (or making themselves its owner), which brings that group's grants and folder allow-lists. | Self-add (§7.3) and self-join of a group (§4.3) both need step-up, are audited and notify the book Admins, group owners and rule managers concerned. Group maintainers legitimately reach what their group reaches; that is by design and visible in the access matrix. | `TestOrg_SelfAddAuditedAndNotified`, `TestGroups_AdminSelfJoinAuditedAndNotified` (E1) |
| T6 | **Stolen admin session** (`lps_` cookie or `lpa_` token). | SPEC-ADMIN §7 stays: BFF, `__Host-` cookie, 12 h cap, 30 min idle, Origin + CSRF, step-up for privilege actions. New privilege actions in §15.2 all need step-up; with MFA the step-up asks the factor too (§13.4). Provider secrets and `LUMI_SECRET_KEY` are never returned. Minting `lpa_` stays CLI-only. | `TestAdmin_EnterpriseRoutesNeedStepUp`, `TestAdmin_StepUpAsksFactorWhenEnrolled` (E3/E4) |
| T7 | **Confused deputy between group grants and agent tokens**: an `lpk_` reaches a book or folder its owner reaches only through a grant it should not use, or reaches more than its owner. | Agent capabilities = the owner's *effective* capabilities (grants and ceilings included) ∩ token scope ∩ `ai_policy` − hard floor, and the owner's folder visibility applies unchanged (§6.5). A token's `books` list names vault ids the owner could read **at mint**; access is re-resolved on every request, so losing a group drops the token's access at once. | `TestAgent_GroupGrantIntersection`, `TestAgent_FolderACLApplies`, `TestAgent_LosesGroupLosesBook`; vectors `access/resolve.json` (agent cases) (E1/E5) |
| T8 | **Folder ACL bypass** through any surface: WS, `/changes`, `/diff`, `/snapshot`, `/content`, `/state-vector`, search, graph, backlinks, transclusion, `/ops` (multi-note ops), `/outline`, `/structure`, SSE (`vault.head`, `ai.changeset`, `ai.confirm`), book audit, book settings, files, ICS feed, copies, import, export, changeset revert, idempotent op replays, AI confirmations, federation frames, mirror, publish, agent routes. | One visibility filter (§8.4) used by every listed surface (§8.5 table, normative); hidden notes are absent, never `403`. A route-table lint test fails when a handler that reads notes does not call the filter. | `TestFolderACL_LeakMatrix` (every row of §8.5), `TestFolderACL_RouteLint`, `TestFolderACL_AdminCannotDeleteHiddenRule`, `TestFolderACL_ParentRenameLeavesHiddenSubtree` (E5) |
| T9 | **Existence oracle**: a 403 versus 404, timing, an id collision (`hello-2`), a pagination count, or a path conflict reveals a hidden note. | Hidden = not found, same body and status (§8.6). The visibility check runs before any disk read. Notes in restricted folders carry opaque ids (§8.7), assigned on create, on move-in and to every existing note when a rule is created or widened, so title-derived ids never collide with them. Counts and pages are computed after filtering. | `TestFolderACL_HiddenEqualsMissing`, `TestFolderACL_NoIDCollisionOracle`, `TestFolderACL_CountsAfterFilter`, `TestFolderACL_TimingParity` (E5) |
| T10 | **SSRF through discovery, JWKS, token, userinfo, Graph or GitHub URLs.** | Every outbound call goes through a `NetPolicy` like `federation/netguard.go`: https only, the IP resolved at each dial must be public unicast unless in `LUMI_SSO_ALLOWED_CIDRS`, no proxies, **no redirects**, 5 s timeout, response caps (§9.7). | `TestSSO_SSRFMetadataIP` (169.254.169.254), `TestSSO_SSRFPrivateCIDR`, `TestSSO_SSRFRedirectRefused`, `TestSSO_SSRFRebindAtDial` (E2) |
| T11 | **Open redirect** through `return_to` on start or callback. | `return_to` is chosen at start from a fixed allow-list (§9.3) and stored in the state row; the callback never reads a redirect target from its query. An invalid or unknown `state` renders a static error page, never a redirect. | `TestSSO_ReturnToAllowlist`, `TestSSO_CallbackNeverRedirectsOnBadState` (E2) |
| T12 | **CSRF, login CSRF, `state` fixation**: an attacker makes the victim's browser complete the attacker's login, or replays a `state`. | `state` is 32 random bytes, single use, 10 min, stored hashed; it is bound to a `__Host-lumi_sso` cookie set at start (Path=/, SameSite=Lax, HttpOnly, Secure) whose value must match at callback, with `response_mode=query`; the panel BFF has its own binding cookie (§9.10); PKCE (S256) between server and IdP; `nonce` bound to the state. The session reaches the app only through a PKCE handoff code whose verifier never left the app (§9.3). | `TestSSO_StateSingleUse`, `TestSSO_StateNeedsBrowserBinding`, `TestSSO_NonceReplay`, `TestSSO_HandoffNeedsVerifier`, `TestPanelSSO_StateNeedsBFFBinding` (E2/E3) |
| T13 | **Token leakage in logs, Referer or URLs.** | Codes, `state`, ID/access tokens, client secrets, device and user codes, TOTP codes and recovery codes are never logged, never stored in clear, never put in a query string after the callback; the handoff code rides in the URL **fragment**; callback responses send `Referrer-Policy: no-referrer` and `Cache-Control: no-store`. IdP access tokens are discarded after the login request. | `TestSSO_SecretsAbsentFromLogsAndResponses`, `TestDeviceFlow_CodesNotLogged` (E2) |
| T14 | **Device code replay or brute force; device-flow phishing.** | `device_code` 32 random bytes, stored hashed, single use, 10 min; `user_code` 8 characters from a 20-letter alphabet; polling below the interval → `slow_down`; 5 wrong user codes per session per 10 min, and per approving user and globally (§11.2), then `429`; approval needs an authentication at most 5 min old; the approval page names the client, its label and request time and needs an explicit click (§11). | `TestDeviceFlow_Vectors` (all of `device-flow/flow.json`), `TestDeviceFlow_UserCodeBruteForce`, `TestDeviceFlow_ConsumedCodeIsInvalidGrant` (E2) |
| T15 | **Federation trust confusion across orgs**: a peer that one org trusts acts for another URL, or a key is swapped. | Trust is pinned to `(url, public key)` (§14.2). A key rotation is accepted only when signed by the pinned key; anything else needs an org admin to re-pin (audited). Subjects `group@peer` are resolved only against the peer that signs them and are bounded by the link and trust ceilings. | `TestFed_TrustPinnedKey`, `TestFed_RotationNeedsOldKeySignature`, `TestFed_RemoteGroupOnlyFromItsPeer` (E6, integration) |
| T16 | **Revocation lag**: a removed member, group, grant, folder rule or peer keeps a live socket or relay session. | Every access change re-resolves affected users and closes their live sockets within **5 s** (`4403` or `4410`, §8.8) and emits `vault.access`/`vault.revoked`; revoking trust severs relay sessions within 5 s (§14.4). The 2-minute periodic revalidation stays as a backstop. | `TestRevocation_GroupRemovalClosesWSWithin5s`, `TestRevocation_FolderRuleClosesWS`, `TestFed_RevokedPeerCutWithin5s` (E1/E5/E6, integration) |
| T17 | **Grant escalation**: a group maintainer, or a member with `members.manage`, grants a role above their own, or nests a group into one that carries a stronger grant. | Granting follows `capguard.AuthorizeGrant`: the actor's effective capabilities MUST cover the role's (owner exempt). Re-parenting a group is a group-admin act (org admin/owner) because it changes inherited grants; maintainers cannot re-parent (§4.3). | `TestGrants_NoEscalation`, `TestGroups_MaintainerCannotReparent`; vectors `access/grants.json` (E1) |
| T18 | **Group cycles or unbounded depth** make the resolver loop or explode. | Depth ≤ 5 (root = level 1), cycle check on every create and re-parent inside one transaction holding a lock on the group tree (§4.2). The resolver walks parents with a hard cap. | `TestGroups_CycleRefused`, `TestGroups_DepthCap`; vectors `access/tree.json` (E1) |
| T19 | **Admin lock-out** by disabling password login, enforcing MFA, or disabling the only provider. | Password login can leave `enabled` only from a session that was itself established by an enabled SSO provider and belongs to a server admin; MFA enforcement grants enrolment-only sessions instead of refusals; disabling a provider warns with the number of accounts that would lose their only sign-in; CLI break-glass on the host (§12); SSO-only accounts complete step-up by fresh SSO re-authentication (§13.4); the password lockout never blocks SSO, and password attempts refused by policy never count (§10.1, §12). | `TestPolicy_PasswordLoginNeedsSSOAdminSession`, `TestPolicy_MFARequiredEnrolmentOnly`, `TestCLI_BreakGlassRestoresPassword`, `TestStepUp_SSOReauth`, `TestSSO_LockoutDoesNotBlockSSO` (E2/E4) |
| T20 | **Provider secret theft from the database or a backup.** | Client secrets and TOTP seeds are AES-256-GCM encrypted with `LUMI_SECRET_KEY`, bound by associated data to table, row and column (§9.8). Saving a provider without the key is refused. The key never lives in the database. | `TestSecrets_AADBindsRow`, `TestSecrets_RefuseWithoutKey`, `TestSecrets_RotationReencrypts` (E2) |
| T21 | **ID token forgery**: `alg: none`, HS256 with the public key as secret, wrong `aud`/`iss`, expired, replayed `nonce`, unknown `kid`. | Strict validation (§9.5): allow-list RS256 and ES256 only; key from JWKS by `kid`; exact `iss`; `aud` contains the client id and `azp` equals it when present or when `aud` has several values; `exp`, `iat`, `nbf` with 60 s skew; `nonce` from the state. | `TestSSO_IDTokenVectors` (all of `sso/idtoken.json`), `TestSSO_JWKSRotation` (E2) |
| T22 | **MFA bypass**: replayed TOTP, brute force, recovery code reuse, SSO used to skip a required lumi factor. | ±1 step window, last accepted step stored per factor (replay refused), 5 failures per MFA challenge and the account lockout counter, recovery codes hashed and single use; SSO counts as MFA only when the provider is trusted for it and `amr` says so (§13). | `TestMFA_TOTPRFC6238Vectors`, `TestMFA_TOTPReplay`, `TestMFA_RecoveryCodeSingleUse`, `TestMFA_SSOWithoutAMRNeedsFactor` (E4) |
| T23 | **Peer server receives restricted content** it has no user entitled to. | From E6: home sends a note on a link only if some subject of that peer may read its path; folder rules travel in the signed control state; a note moving into a restricted folder is sent as a delete to links that lose it (§14.5). Publish mirrors never carry restricted folders. Between E5 and E6 restricted notes are sent on no link at all, and home drops follower frames touching restricted prefixes (§14.5). | `TestFed_RestrictedNeverSentToUnentitledPeer`, `TestFed_E5NoRestrictedOnAnyLink`, `TestFed_FollowerWriteIntoRestrictedDropped`, `TestPublish_RestrictedNeverPublished` (E5/E6) |
| T24 | **Offline replicas keep hidden content** after access is lost, or a `404` on a hidden note turns unsent edits into a visible "conflito offline" copy. | On `4410`, `vault.revoked` or a folder change (§8.8) clients drop the affected replicas and never offer them for export. Before turning a `404`/`4404` into a conflict copy, clients read `/changes`: `deleted` entries carry `reason` (`deleted`, `hidden`, `rekeyed`), and only `deleted` yields a copy. Residuals R4, R9. | web `replica.folder-loss.test.ts`, Apple `ReplicaFolderLossTests`, TUI `TestBases_DroppedOnHidden` (E8) |
| T25 | **Audit tampering or silent gaps.** | Audit rows are append-only from the API; every enterprise mutation writes one (§16.1); the retention prune writes a summary row; exports are themselves audited. | `TestAudit_EveryEnterpriseMutation` (table test over §16.1), `TestAudit_PruneWritesSummary` (E7) |
| T26 | **Lateral movement by an org guest** (contractor) through org-wide grants. | Organization grants (`subject org`) never apply to guests; guests reach only books granted to them directly or through a group they were explicitly added to (§6.2). | vectors `access/resolve.json` (guest cases) (E1) |
| T27 | **Open signup through JIT**: a provider on a public issuer (Google without `hd`, GitHub without orgs) with JIT creates org members for anyone. | JIT can be enabled only with a restriction or an explicit, stepped-up `jit_unrestricted` (§9.1). | `TestSSO_JITNeedsRestriction`; vectors `sso/linking.json` (E2) |
| T28 | **Derived sessions outlive their root**: device-flow and device-link sessions minted from an SSO session survive provider disable and `sso_session_ttl`. | Every session records its root `auth_method` and never outlives its parent; disabling a provider ends descendants (§9.8, §11.3). | `TestSessions_DerivedCappedByParent`, `TestSSO_DisableProviderEndsDerived` (E2) |

### 1.5 Residual risks (accepted)

- **R1 Operator reads everything.** Folder ACLs and personal-book privacy are enforced by the server process. Anyone with the database, the disk or the backups reads plaintext. Operator-proof secrecy is a sealed book (O3, `SPEC-ESPELHO-SELADO` Part B).
- **R2 Activity timing in restricted folders.** `vault.head` is per book; a member without access sees the head move while `/changes` returns nothing for it. They learn "something changed somewhere", never what or where. Likewise `vault.updated{fields:["folders"]}` tells members that some rule changed, and a `4410` (versus `4404`) or a `hidden` tombstone tells someone who could see a note that it was hidden rather than deleted.
- **R3 Restricted folder names to someone who guesses them.** A write under a restricted prefix answers `403 folder_denied` without saying whether anything exists there (§8.6). A person who guesses the exact folder name and tries to write learns that the prefix is restricted. Name restricted folders accordingly; the panel says so.
- **R4 What was seen stays seen.** Revocation is not retroactive for content a person already read or copied.
- **R5 IdP state between logins.** lumi does not poll the IdP; a user disabled in the IdP keeps their lumi session until it ends. The org policy `sso_session_ttl` (default 7 days for SSO sessions) bounds this, and disabling the user in lumi is immediate.
- **R6 Device-flow phishing** cannot be ruled out by protocol; §11.4 makes it visible and explicit.
- **R7 A compromised peer** holds whatever home sent it (unchanged from `SPEC-ESPELHO-SELADO` §A16).
- **R8 A server admin can take over an account** (set its password, reset its MFA, pre-link an identity once the user confirms, or simply read the database as operator, R1). The API paths are audited, end the user's sessions and notify the user (§7.4), so a takeover is detectable, not impossible.
- **R9 Very long offline edits.** A client offline for longer than tombstone retention (30 days) gets `410 resync_required` and cannot tell a hidden note from a deleted one; its unsent edits may become a conflict copy. The copy holds only text that client already had (R4).

---

## 2. Compatibility: servers that configure nothing

- A server MUST behave byte-identically on every existing route, payload, close code and feed event while `organizations` is empty and no identity provider, folder rule, group or policy exists. Golden route tests (`TestCompat_NoOrgGolden`) pin this in E1 and every later wave.
- Without an organization the server sends **no** new field: `kind`, `group` and `access` (§5.5) appear only once an organization exists, so `TestCompat_NoOrgGolden` compares byte for byte. Clients treat a missing `access` as "direct membership".
- Exceptions, additive and independent of any organization (E1): `GET /api/vaults/:vault/members` carries `invited_by` (LUMI-21) on memberships created through an invite after E1, omitted when unknown; invites addressed to an account by username (LUMI-26, `invites.invitee_user_id`) never appear in `GET /api/vaults/:vault/invites`, so the list cannot tell the inviter that a username exists (the invitee lists, accepts or declines them under `/api/users/me/invites`).
- Single sign-on, MFA, the device flow and the policies of §12–§13 do **not** need an organization: they live in `server_settings` and work on any server once configured (JIT users then get no org role). Configuring them is the opt-in; an unconfigured server is unchanged.
- Existing books get `kind = 'standard'`; existing memberships stay direct memberships; seed roles are unchanged.
- The migrations in §17 only add tables and nullable or defaulted columns.

---

## 3. Organization

### 3.1 Model (owner decision O1)

- A server holds **zero or one** organization (`organizations`, a single row, enforced by a unique constant column). There is no `org_id` on other tables.
- While the organization exists, every active local account has exactly one org role in `org_members`: `owner`, `admin`, `member` or `guest`. Federated users (`user@peer`) are not org members.
- Creating the organization (`POST /admin/v1/org` or `lumi-server org create --owner <user>`) MUST name at least one `owner`; the host CLI is `lumi-server org create --name n --slug s --owner <user> [--owner …] [--retention-days 365] [--default-role member|guest]` (audited `org.create`, `409 org_exists` if one exists), and `lumi-server org show [--json]` prints it; every existing active account becomes `member`. The create form asks for the audit retention explicitly (prefilled 365 days, §16.2); it never changes silently. New accounts get the org's `default_role` (`member` unless set to `guest`); a provider MAY override it for its JIT users (§10.3).
- The last `owner` cannot be demoted, disabled or deleted (`409 last_org_owner`). Deleting the organization (`DELETE /admin/v1/org`, step-up) is refused (`409 org_in_use`) while any group, group or org book, `subject org` grant or `org` folder ACL row exists; it then returns the server to §2 behaviour.

### 3.2 Org roles

| Role | May |
|---|---|
| `owner` | Everything `admin` may, plus change org `owner`/`admin` roles and the org's name. |
| `admin` | Create, edit, re-parent and delete groups; set any group's members and roles; set `member`/`guest` org roles; create org books; read the metadata of every book (§7); self-add to group and org books (§7.3). |
| `member` | Create `personal` and `standard` books; create `group` books for groups they own or maintain; receive organization grants. |
| `guest` | Use books granted directly or through groups they were explicitly added to. Cannot create books except `personal` (§5.2), never receives organization grants (T26), cannot list groups beyond their own, and never exercises `book.kind` (a kind change by a guest is `403`, whatever their book role). |

- Org roles are **not** book roles. An org `owner` or `admin` has no capability in any book unless a book role, grant or §6.3 rule gives it.
- Server administration stays with `users.server_admin` (admin API and panel). A server admin can do everything an org owner can through `/admin/v1`. An org owner who is not a server admin uses the public API (§3.3); the panel login keeps requiring `server_admin` (brief decision 6).

### 3.3 Public org routes (session only, never `lpk_`)

| Route | Who |
|---|---|
| `GET /api/org` | any org member: `{name, slug, my_role, mfa, password_login}` (policy values the client needs) |
| `GET /api/org/members?q=` | `member` and above: username, display name, org role. Guests: `403` |
| `PATCH /api/org/members/:user` `{role}` | `admin` (`member`↔`guest`), `owner` (any) |
| `GET /api/org/books?kind=&q=` | `admin`, `owner`: book metadata per §7 |
| `POST /api/org/books/:vault/self-add` `{role}` | `admin`, `owner`; group and org books only; step-up (§13.4) |

---

## 4. Groups

### 4.1 Model

- `groups(id, slug, name, parent_id, depth, description, created_by, created_at)`. `slug` is unique on the server (`[a-z0-9][a-z0-9-]{0,62}`) and is the stable name in claims mappings and federation (`slug@server`).
- `group_members(group_id, user_id, role, manual, idp_provider_id, added_by, added_at)`; `role ∈ {owner, maintainer, member}`. A row exists while `manual` is true or `idp_provider_id` is set (§10.4).
- Groups require an organization. Guests may be group members.

### 4.2 Nesting, depth, cycles

- A root group has `depth = 1`; a child has its parent's depth + 1; **depth ≤ 5** (`409 group_depth`). Re-parenting MUST check the whole moved subtree: `depth(new parent) + height(subtree) ≤ 5`.
- A re-parent that would make a group its own ancestor is refused (`409 group_cycle`). Create and re-parent run in one transaction that locks the group tree (`SELECT … FOR UPDATE` on the affected rows, or an advisory lock), so two concurrent re-parents cannot form a cycle.
- Vectors: `access/tree.json`.

### 4.3 Who manages a group

| Action | Who |
|---|---|
| Create a root group | org `admin`/`owner` |
| Create a sub-group | org `admin`/`owner`, or an `owner` of the parent group |
| Rename, edit description | group `owner`, org `admin`/`owner` |
| Add/remove `member` | group `owner`/`maintainer`, org `admin`/`owner` |
| Set `maintainer`/`owner` | group `owner`, org `admin`/`owner` |
| Re-parent | org `admin`/`owner` only (it changes inherited grants, T17) |
| Delete | org `admin`/`owner`; refused while the group has sub-groups (`409 group_has_children`) or owns books (`409 group_owns_books`) |

- **Self-join.** An org admin/owner (or server admin) who adds themselves to a group, or raises their own group role, does so only with step-up; the server audits `group.self_join` and notifies the group's owners, the Admins of every book the group's grants reach (inheritance included) and the managers of every folder rule naming the group (`TestGroups_AdminSelfJoinAuditedAndNotified`). Group owners get the account-feed event `notice` `{reason:"group_self_join", group_id, actor}` (new in E1; it changes no access); book Admins get `vault.access{reason:"group_self_join", actor}` as in §7.3; folder-rule managers are notified once E5 adds folder rules. Like every feed event, a notice is not replayed to a user who is offline when it is sent.
- The last `owner` of a group that owns books cannot leave or be removed (`409 last_group_owner`) unless an org admin does it, in which case the group's book ownership moves per §5.3.
- Deleting a group deletes its memberships, its grants (`book_grants`, `folder_acl` rows with that subject) and its claim mappings in the same transaction; affected users are re-resolved (§6.7).

### 4.4 Group routes (session only)

`GET /api/groups` (the caller's org: members see all groups' names and parents; guests see only their own), `GET /api/me/groups`, `POST /api/groups`, `GET/PATCH/DELETE /api/groups/:group`, `GET /api/groups/:group/members`, `PUT /api/groups/:group/members/:user {role}`, `DELETE /api/groups/:group/members/:user`, `POST /api/groups/:group/parent {parent_id|null}`. Admin API mirrors these under `/admin/v1/groups` (§15).

---

## 5. Book kinds

### 5.1 Kinds

| Kind | Owning subject | Members | Notes |
|---|---|---|---|
| `standard` | a user (`owner_user_id`) | direct members, grants | Every book that exists today. The default of `POST /api/vaults`. |
| `personal` | a user | **the owner only**; no grants, invites, federation or publish | LGPD-private (§7). To share, convert it to `standard` (§5.4). |
| `group` | a group (`owner_group_id`) plus a responsible user (`owner_user_id`) | direct members, grants; the owning group's owners hold Admin (§6.3) | Team books. |
| `org` | the organization plus a responsible user | direct members, grants | Company-wide books (handbook, policies). |

- `vaults.kind`, `vaults.owner_group_id` (non-null iff `kind = 'group'`), and `vaults.read_only` (§6.4) are new columns.
- The resolver MUST ignore every grant and every non-owner membership row of a `personal` book (defence in depth; vectors `access/resolve.json` "personal").

### 5.2 Who creates which kind

| Kind | Who | Without an organization |
|---|---|---|
| `standard` | any account except org `guest` | everyone (today's behaviour) |
| `personal` | any account | available |
| `group` | `owner`/`maintainer` of the group, org `admin`/`owner` | not available (`422 org_required`) |
| `org` | org `admin`/`owner` | not available (`422 org_required`) |

`POST /api/vaults` accepts `{name, slug?, kind?, group_id?}`. Creating a `group` book writes one grant `(group, Editor, inherit)` unless the request names another seed role, and makes the creator a direct `Admin`. Creating an `org` book writes no grant (an org book starts private to its creator).

### 5.3 Ownership when people leave

- `group` book: when `owner_user_id` leaves the owning group, loses its last group role, or is deleted, ownership moves to the longest-standing `owner` of the owning group, else its longest-standing `maintainer`, else the longest-standing org `owner`. `org` book: to the longest-standing org `owner`. The move is audited (`vault.owner_auto_transfer`) and emits `vault.updated{fields:["owner"]}`.
- `personal` and `standard`: unchanged (SPEC.md LGPD erasure rules: sole-admin books need a transfer or explicit deletion).
- `POST /api/vaults/:vault/transfer-ownership`: for a `group` book the recipient MUST be a member of the owning group; for an `org` book an org member (not guest).

### 5.4 Changing kind

`PATCH /api/vaults/:vault {kind, group_id?}` needs the new capability `book.kind` (granted by `*`, i.e. the seed Admin) plus:

- → `group`: the actor is `owner`/`maintainer` of the target group or an org admin.
- → `org`: the actor is an org admin.
- → `personal`: only from `standard`; the actor is the book owner, the book has exactly one member, no grant, no pending invite, no folder rule, no federation link, no publish mirror and no `lpk_` token naming it. Group and org books never become personal (they must first be transferred out of the org's hands by an org admin, which makes them `standard`).
- → `standard`: the actor is the owner (from `personal`) or holds `book.kind`.
- A personal book never becomes `group` or `org` directly (`409 book_kind`, detail "a personal book becomes standard first"): its owner changes it to `standard`, then a group owner or org admin changes the kind.
- Federated books refuse kind changes (`409 federated`). Every change is audited (`vault.kind_change`) and emits `vault.updated{fields:["kind"]}`.

### 5.5 Payload

`GET /api/vaults` and `GET /api/vaults/:vault` gain, per book:

```json
{"kind": "group", "group": {"id": "…", "slug": "engenharia", "name": "Engenharia"},
 "access": {"level": "edit", "read_only": false,
            "via": ["direct", "group:engenharia"], "ceilings": []}}
```

- `level ∈ {admin, edit, comment, read}` derived from the effective capabilities (§6.6); `via` lists every source that contributed (§6.6); `ceilings` lists the ceilings that removed something (`archived`, `read_only_book`, `mirror`, `agent`).
- Without an organization the server sends none of these fields (§2); clients MUST tolerate their absence. `via` names groups by slug.
- `vault.access` feed events gain the same `access` object.

---

## 6. Grants and the effective role

### 6.1 Grants

- `book_grants(id, vault_id, subject_kind, subject_id, subject_ref, role_id, no_inherit, created_by, created_at)`; `subject_kind ∈ {group, org, remote_group}` (`remote_group` is reserved for E6, §14.3). Direct user access stays in `vault_members`: a "user grant" **is** a membership.
- At most one grant per `(vault, subject)`. `role_id` references a role of the same book (seed or custom).
- Creating, changing or deleting a grant needs `members.manage` in the actor's **effective** capabilities (owner included: an archived book takes no grant changes). Then no escalation: a role with a wildcard entry (`*`, `x.*`) may be granted only by the book owner (wildcards stay structural, so a role never reaches capabilities added later); every exact entry must be in the actor's effective set; the owner is exempt from these two checks. This rule is for grants only: invites and role changes keep today's `capguard.AuthorizeGrant` (§2). Vectors: `access/grants.json`. A grant on a `personal` book is refused (`409 book_kind`); a `subject org` grant without an organization is `422 org_required`.
- Routes (session only, `members.manage`; listing needs only membership, and a guest sees group names only for groups they belong to, other groups as "Outro grupo"): `GET /api/vaults/:vault/grants`, `PUT /api/vaults/:vault/grants {subject_kind, subject_id, role_id, no_inherit}`, `DELETE /api/vaults/:vault/grants/:id`.
- "Read-only access for some" is a grant of a role without write capabilities (seed `Viewer`). v1 has **no** per-grant read-only flag: a flag that clamped the whole effective role would be a deny rule (brief §4 decision 4). Book-wide read-only is the `read_only` book flag (§6.4).

### 6.2 Which grants apply to a user

For user `u` and book `b`:

1. **Direct**: `vault_members(b, u)`.
2. **Owner**: `u = b.owner_user_id` → the seed `Admin` role (as today: owners always hold Admin).
3. **Group**: a grant to group `g` applies when `u` is a member (any group role) of `g`, or — unless the grant is `no_inherit` — of any descendant of `g`. Inheritance goes **down** the tree only.
4. **Owning group's owners**: on a `group` book, every `owner` (not `maintainer`) of `b.owner_group_id` holds the seed `Admin` role (`via: group-owner:<slug>`). Owners of ancestor groups do not.
5. **Organization**: a `subject org` grant applies to org `owner`, `admin` and `member`, never to `guest` (T26).
6. A `personal` book uses rules 1 and 2 for its owner only.
7. Disabled or locked accounts never reach the resolver (the auth layer refuses them first).

### 6.3 Effective capabilities

```
base(u, b)  = ∪ caps(role) for every applicable source in §6.2
eff(u, b)   = base
              ∩ ARCHIVE_KEEP              if b.archived_at is set
              ∩ READ_ONLY_KEEP            if b.read_only and vault.manage ∉ base
              ∩ MIRROR_KEEP               if b is a mirror on this server
eff_agent   = eff ∩ scopeCaps(T) ∩ policyCaps(ai_policy(b)) ∩ note.*      (§6.5)
level(u, b, path) per §8.3
```

- Union, not "the highest role": with custom roles that are not ordered, the union is the only deterministic answer, and for ordered seed roles it equals the highest.
- `ARCHIVE_KEEP = {note.read, vault.export, audit.read}` (writes answer `423 vault_archived`, SPEC-ADMIN §2.2). `READ_ONLY_KEEP = {note.read, note.comment, vault.export}`: a read-only book keeps comments for everyone and full rights for holders of `vault.manage`. `MIRROR_KEEP = domain.MirrorCapabilities = {note.read, vault.export}` (unchanged).
- Federation link ceilings apply to frames, not to local users (`SPEC-ESPELHO-SELADO` implementation notes; §14.5).
- `capguard.Require` stays the single choke point. `Resolver.RoleForUser` returns a synthetic `domain.Role` whose `Capabilities` is `eff`, with `MirrorReadOnly` set as today, plus the `via` and `ceilings` lists for the `access` payload. The federation-aware `ControlResolver` keeps answering follower books from the replicated control state, with group subjects per §14.3.

### 6.4 The read-only book flag

`vaults.read_only` (`PATCH /api/vaults/:vault {read_only}`, `vault.manage`). Clients show the seal "Somente leitura"; WS edit tickets for users clamped by it answer `403 {"error":"read_only_book"}`; read sockets work. Comments stay possible.

### 6.5 Agents

SPEC-AI §3.2 becomes `effective(V) = eff(U, V) ∩ scopeCaps(T) ∩ ceiling(ai_policy(V)) − HARD_FLOOR`, where `eff` includes every grant and ceiling above, and every path check uses the owner's folder levels (§8.3). The token's `books` list is checked against the owner's current access on every request. Group membership is never a reason to widen a token. Vectors carry agent cases.

### 6.6 Level, `via` and `ceilings`

- `level`: `admin` if `vault.manage ∈ eff`; else `edit` if `note.edit`; else `comment` if `note.comment`; else `read` if `note.read`; else no access (the book is absent from lists).
- `read_only` = `note.read ∈ eff` and `note.edit ∉ eff`.
- `via`: sorted, each of `owner`, `direct`, `group:<slug>`, `group-owner:<slug>`, `org` that applies to the user and whose role grants at least one capability (a source is listed even when another source grants the same capabilities).
- `ceilings`: sorted, each of `archived`, `read_only_book`, `mirror`, `agent` that removed at least one capability present before it.

### 6.7 Change propagation (the 5 s rule)

- Any change to `org_members`, `group_members`, `groups.parent_id`, `book_grants`, `vault_members`, `folder_rules`/`folder_acl`, a book's `kind`/`read_only`/`archived_at`, or a user's disablement MUST, after commit:
  1. invalidate the resolver cache for every affected user (a group change affects every member of its subtree);
  2. re-authorise each affected user's live WS sockets **within 5 s**: a socket that lost `note.read` on its note closes `4403` (book access lost) or `4410` (the note became hidden, §8.8); an edit socket that lost `note.edit` closes `4403`;
  3. emit `vault.access` (changed level or access) or `vault.revoked` (lost) to the affected users' feeds, and `vault.updated{fields:["folders"]}` for folder changes (§8.8).
- The periodic 2-minute revalidation (`wsync.RevalidateInterval`) stays.
- Resolver performance: p99 under 1 ms warm (cache keyed by user, invalidated as above), benchmarked against `docs/PERF-BUDGETS.md` server live path; `GET /admin/v1/access/matrix` answers within 300 ms for 5 000 users and 1 000 books.

---

## 7. Admin visibility and LGPD (owner decision O2)

### 7.1 What admins see

| Book kind | Org admin/owner (`/api/org/books`) and server admin (`/admin/v1/vaults`) see |
|---|---|
| `personal` | **Metadata only**: name, owner (username), created, size in bytes, note count, attachment count, last activity time. Never: content, titles, paths, member list (it has only the owner), audit rows that name notes, AI activity per note. |
| `group`, `org`, `standard` | The same metadata plus members, grants, roles, federation links, publish state, `ai_policy`. Never content. |

- No admin route returns note bodies, titles or paths for any book (SPEC-ADMIN §7.6). **Change in E1:** today `GET /admin/v1/audit` returns raw payloads, and note actions store `path`, `title`, `old_path`, `new_path` (`internal/notes` `recordAudit`). E1 MUST strip those keys and note ids from every admin audit response and from the audit exports (§16.2), for all books (`TestAdmin_AuditPayloadHasNoPaths`). The book-level audit (`audit.read`) keeps them, filtered per §8.5. `GET /admin/v1/vaults/{id}/members` on a personal book returns only the owner.
- **No break-glass in v1**: no route, CLI or setting gives anyone access to another user's personal book. A future break-glass (legal hold) is a new owner decision and a new spec section; the schema reserves nothing for it.

### 7.2 What admins may do to a personal book

Delete it through user erasure (existing LGPD path) or `DELETE /admin/v1/vaults/{id}` with step-up (counts and name re-typed), archive it, and see its size. Not: transfer, join, export, copy, federate, publish, set `ai_policy`, change kind.

### 7.3 Self-add to group and org books

`POST /api/org/books/:vault/self-add {role}` (or `/admin/v1/vaults/{id}/self-add`): org admin/owner (or server admin), step-up, `group` and `org` books only (`409 book_kind` otherwise). The actor becomes a direct member with the requested role (any role, since org admins are trusted for the org's books). The server audits `org.self_add` with actor and role, and sends every book Admin a feed event `vault.access{reason:"org_self_add", actor}` that clients surface as a notice ("<nome> (admin da organização) entrou neste livro como <papel>"). Removing oneself later is an ordinary member removal.

---

### 7.4 Admin credential actions on a user

- `POST /admin/v1/users/{id}/password` (exists), `POST /admin/v1/users/{id}/mfa/reset` and `POST /admin/v1/users/{id}/identities` all need step-up, end every session of the user (derived ones included), and leave a notice the user sees at the next sign-in on every client ("Um administrador redefiniu sua senha / seu segundo fator / vinculou uma identidade em <data>") plus a `session.ended` event.
- An identity pre-link is created **pending**: it signs in nobody until the user confirms it from a session of their own (`POST /api/users/me/identities/:id/confirm`, which requires the user's password or existing factor). A pending link expires after 7 days.
- These paths are how operators recover accounts; they are audited and visible to the user, not prevented (R8).

## 8. Folder permissions and restricted folders (owner decision O3)

### 8.1 What it is and is not

- A **restricted folder** is a folder whose notes and attachments are visible only to an allow-list. It is **server-enforced access control**. The operator, the database and backups still hold plaintext (R1). Operator-proof secrecy needs a sealed book (`SPEC-ESPELHO-SELADO` Part B, LUMI-10).
- v1 has no other folder rules: no per-folder deny on open folders, no per-folder write-only.

### 8.2 Model

- `folder_rules(id, vault_id, prefix, prefix_fold, restricted, sealed_keyring_id, created_by, created_at)`; `prefix` is a folder path ending in `/` (`RH/`, `RH/Salários/`); `prefix_fold` is its fold (§8.3); unique per `(vault_id, prefix_fold)`. `restricted` is always true in v1. `sealed_keyring_id` is NULL in v1 and reserved for "restricted folder = sealed sub-keyring" (§8.10).
- `folder_acl(rule_id, subject_kind, subject_id, subject_ref, level)`; `subject_kind ∈ {user, group, org, remote_user, remote_group}` (remote kinds reserved for E6); `level ∈ {read, write}`. `none` is the default for anyone not listed and is never stored.
- Capability `folder.manage` (new; held by `*`) manages rules, and only for folders the actor can see at `write` level.
- Anti lock-out: a rule MUST keep at least one `write` row whose subject resolves to at least one active user (`409 rule_lockout` otherwise). On a `group` or `org` book, if every such user leaves, an org admin may add a manager through `POST /admin/v1/vaults/{id}/folders/{rule}/managers` (step-up, audited, the remaining allow-list and the book Admins are notified); on `standard` and `personal` books the owner is always on the list.

### 8.3 Level of a path

```
fold(p)        = lower(NFC(p))                       // Unicode simple lower-case
match(rule, p) = fold(p) starts with rule.prefix_fold   // prefixes end in "/", so "RH/" never matches "RH2/x.md"
L(rule, u)     = write  if u = book owner and b.kind ∈ {standard, personal}   // the owner is on every allow-list there
               = max level of every acl row of rule whose subject applies to u, else none
                 (subject applies: user = u; group = u in the group or a descendant; org = u is org owner/admin/member)
folder(u, b, p)= min over every rule matching p of L(rule, u); write when no rule matches
level(u, b, p) = none  if note.read ∉ eff(u, b) or folder = none
               = read  if folder = read or note.edit ∉ eff(u, b)
               = write otherwise
```

- Nested restricted folders **narrow and never widen**: a path inside `RH/Salários/` needs `RH/` and `RH/Salários/` to both allow the user.
- `level` caps capabilities on a path: at `read`, only `note.read` (and `vault.export` of what is visible) applies; at `none`, nothing does. A folder level never adds capabilities the book role lacks.
- Book Admins who are not the owner are **not** implicitly on allow-lists. On `group` and `org` books nobody is: ownership there moves automatically (§5.3), and an automatic owner must not inherit every secret. Org and server admins never are.
- Vectors: `access/resolve.json` `paths`.

### 8.4 The visibility filter

One server function `Visible(ctx, user, vault, path) level` (with a batched form for lists) is the only way any surface decides what a caller sees. It runs **before** any disk or CRDT read, uses the cached effective capabilities and the book's compiled rule set, and is O(rules matching the path). A book with no rules short-circuits to the book level (no cost for books without restricted folders).

### 8.5 Enforcement on every surface (normative)

| Surface | Rule |
|---|---|
| `GET /api/vaults/:vault/notes` (list, paging) | Hidden notes absent; counts, `more` and cursors computed after filtering. |
| `GET …/notes/:id`, `/content`, `/snapshot`, `/state-vector`, `/outline`, `/structure` | Hidden → `404 {"error":"note_not_found"}`, identical to a missing note. |
| `POST …/notes`, `PATCH …/notes/:id` (move/rename), `DELETE`, `POST …/diff` | A target or source path at level `< write` → `403 {"error":"folder_denied"}` if the path is under a rule the caller cannot see (no existence check first), else the usual capability errors. A hidden source note → `404`. A move that takes a note out of a rule it does not carry along (REST, `/ops`, revert, folder rename, import, federation) needs `folder.manage` and `write` level on that rule, else `403 {"error":"folder_declassify"}`; a revert of a move-in is a move-out. Every destination is checked before any collision check. |
| `POST …/notes/:id/ws-ticket`; WS join and revalidation | Hidden → `404` at mint; an open socket whose note becomes hidden closes `4410 access_lost` (§8.8); `crdt_epoch` is unaffected by ACL changes. Edit tickets need `write` level. |
| `GET …/changes` | Hidden notes and files absent; a note that left the caller's view appears in `deleted` (§8.8). |
| SSE `vault.head` | Stays per book and carries no path or id (R2). |
| SSE `ai.changeset`, `comment.*` and any event naming notes | Note ids the subscriber cannot see are removed; an event left with none is not sent. |
| `POST …/ops` (executor) | Single-note ops on hidden notes → that op's result is `not_found`; multi-note ops (`search`, `agenda.read`, `issue.list`, `project.list`, `project.status`, `roadmap.read`, `sprint.status`, `comment.list`, `template.list`, `links.convert` with book scope, `daily.open`, `task.promote`, `card.promote`, `issue.relocate`, `note.move`) see only visible notes as input and may write only to `write`-level paths. Server-side indexes (issues, comments, agenda, links) are filtered at query time. Search snippets come only from visible notes, and ranking and limits apply after filtering. |
| Wikilinks, transclusion, hover preview, backlinks, graph | Clients compute them from visible notes; a link to a hidden note resolves like a missing note ("unresolved", no title, no count). Server-side backlink or link counts are computed over visible notes only. |
| `PUT/GET/DELETE …/files/*path`, `GET …/files?prefix=` | Same rules by path as notes. |
| `GET …/audit` (book audit, `audit.read`) | Rows whose target path or note is hidden to the reader are omitted, whether the row names the note by path or only by id (`note_id`, `notes[]`, `new_id`, at any depth); an id that resolves to no note or tombstone hides its row. No owner exception (as built: safer). |
| `GET/PUT …/settings` (book settings) | Path-bearing keys (`explorer.folders`, template folder rules, project rules, daily-note folder) under hidden prefixes are omitted on read; a write cannot add or change entries under prefixes the actor cannot see. |
| ICS feed `GET /api/calendars/<lpc_>.ics`, agenda | Filtered by the token owner's levels at request time. |
| `POST …/copies` (book copy) | Copies never include notes or files under any restricted folder, whoever copies; no folder rules are copied. |
| `POST …/import` | Each entry needs `write` level at its path. |
| `GET /api/users/me/export`, `vault.export` | Visible notes only. `/users/me/export` holds no notes; it keeps the user's own audit rows, which may name paths they once could see (R4). Admin LGPD exports contain no content (SPEC-ADMIN §2.9). |
| `lpk_` agent routes | Exactly the owner's view (§6.5). |
| `POST /api/changesets/:id/revert` | Re-checks the caller's level on every note of the changeset at revert time; a hidden note makes that step `not_found` and the revert reports it without naming the note. |
| Idempotent op replays (`op_requests`) | A stored response is replayed only after re-checking that every note it names is still visible to the caller; otherwise the request runs again (and fails as `not_found`). |
| `GET /api/ai/confirmations[/:id]`, approve/deny, event `ai.confirm` | Summaries omit notes the owner can no longer see; approval re-checks visibility and write level before redeeming. |
| Federation frames (replica) | Until E6: restricted notes are sent on **no** link, and home drops (and audits `federation.peer_denied`) any follower frame that creates, edits, moves or deletes a note under a restricted prefix. From E6: §14.5. |
| Mirror | Until E6: restricted notes are never sent. From E6: as replica, clamped to read. |
| Publish (`/api/public/books/…`) | Restricted folders are **never** published, whatever `publish: true` says. |
| Admin API | No content and no paths anywhere (§7). |

### 8.6 No existence oracle

- A hidden note and a missing note produce the same status, body, headers (no `ETag`) and the same order of database work up to the response. The visibility check uses the same query whether or not the note exists.
- Writes into a restricted prefix the caller cannot write fail with `403 folder_denied` **before** any existence check, so the answer is the same whether or not a note exists there (R3 is the accepted residual).
- List, search and index counts are computed after filtering.

### 8.7 Opaque ids inside restricted folders

Note ids are book-unique and derived from titles (`allocateNoteID`). A hidden note with a title-derived id would make `hello` become `hello-2` for an outsider. Therefore:

- A note **created** in a restricted folder gets an opaque id: `n` followed by 26 lowercase Crockford base32 characters (128 random bits), e.g. `n01jf8x3…`.
- A note **moved into** a restricted folder gets a new opaque id in the same transaction: the old id gets a tombstone (`reason = 'hidden'`, §8.8), the CRDT history moves with the note and `crdt_epoch` stays the same (no new lineage: the content is the same history; clients key replicas by id and treat it as a new note).
- **Creating a rule, or widening one by renaming its folder over existing notes**, re-keys every note under it that has a title-derived id, in the same transaction, exactly like a move-in.
- A re-key rewrites the `id:` key of the file's YAML frontmatter on disk (frontmatter is not in the CRDT, CRDT §1, so this is no CRDT edit), keeps the CRDT history and `crdt_epoch`, writes a tombstone `reason = 'rekeyed'` with `new_id` for the old id, closes open sockets of users who still see the note with `4404` reason `rekeyed` (and `4410` for those who do not), and `/changes` gives entitled callers `deleted{id, seq, reason: "rekeyed", new_id}` so clients move panes, replicas and history entries to the new id. Links by path or title keep resolving; links that used the old id literally do not.
- A `rekeyed` tombstone for a title-derived old id goes to every reader of the book; one for an opaque old id goes only to readers of the path before the move.
- Canvases (`.canvas`) keep their path ids.
- A note moved out of a restricted folder keeps its opaque id.
- The allocator for title-derived ids never needs to consider opaque ids (collision probability 2⁻¹²⁸).

### 8.8 Moves, rule changes and clients

- `/changes` `deleted` entries gain `reason ∈ {deleted, hidden, rekeyed}` (and `new_id` for `rekeyed`); servers without restricted folders send only `deleted` entries and MAY omit `reason`.
- **Move into** a restricted folder: users who could see the old path and cannot see the new one get the old id in `/changes` `deleted` with `reason: "hidden"` (tombstone rows carry `old_path` and `reason`; such a tombstone is included for a caller only if the caller can see `old_path` now). Their open sockets close `4410`.
- **Move out**: the note appears in `/changes` as a new note for the users who can now see it.
- **Rename of a restricted folder** goes through `POST …/folders/rename` (§8.9), which rewrites its rules' prefixes in the same transaction as the moves. There is no other server folder rename: a client that renamed note by note would move notes out of the rule, which is refused (`folder_declassify`). Deleting every note of a restricted folder leaves its rule in place.
- **Deleting a restricted folder** (by someone who can write in it) deletes its notes and then its rule.
- **Renaming or deleting a parent folder by someone who cannot see a restricted sub-folder** acts on visible notes only: the restricted sub-tree, its notes and its rule stay at the old prefix, and nothing hidden is moved, deleted or counted in the answer.
- **Creating or changing a rule** (or an ACL row, or a group change that affects one) emits `vault.updated{fields:["folders"]}` to every member. Clients MUST then resync the book from `GET …/notes` (as for `410 resync_required`) and drop every replica, 3-way base, cached body and index entry absent from the result. Files in a TUI working tree are the user's: the TUI stops syncing them and reports them, it does not delete them.
- **Before a conflict copy**: a client holding unsent edits for a note that answers `404` or `4404` MUST read `/changes` first and make a "conflito offline" copy only for `reason: "deleted"` (CRDT-CLIENT-PROTOCOL §5). `hidden` drops the replica without a copy; `rekeyed` moves it to `new_id`. After a `410` the client cannot tell and does not copy (below).
- **Release order**: wave E5 MUST NOT ship before the web and Apple clients handle `4410` and the `reason` field (older web builds reconnect on `4410` and copy on `404`).
- **Close `4410 access_lost`** (new, terminal): the note is no longer visible to this user. Clients MUST drop the doc and its offline replica, MUST NOT create a "conflito offline" copy or offer the text for export, MUST NOT reconnect, and show "Você não tem mais acesso a esta nota." (CRDT-CLIENT-PROTOCOL §5 amendment).
- The TUI deletes its 3-way base for the note, marks the local file as no longer synced (it never deletes it: a working tree may hold unsent edits) and never pushes it again. A TUI push of a hidden note gets `404` or `403 folder_denied` and MUST NOT retry.
- **When the reason cannot be read** (`410`, no tombstone, a network error) clients MUST NOT make a copy (this replaces R9's "MAY copy"). An unknown `reason` reads as `hidden`. A ws-ticket `404 not_found` is handled like `4404`. On `vault.revoked` with a reason other than `deleted` (or none), replicas are dropped without an export offer.
- **TUI** (as built in E8): a `404` push reads `/changes`; `deleted` or no entry → a local "(conflito offline)" copy; `hidden` or `403 folder_denied` → stop syncing the file; `rekeyed` → follow `new_id` (the frontmatter `id:` is rewritten).

### 8.9 Rule routes

`GET /api/vaults/:vault/folders` (rules the caller can see; `folder.manage` for ACL rows), `PUT /api/vaults/:vault/folders {prefix, acl: [{subject_kind, subject_id, level}]}`, `DELETE /api/vaults/:vault/folders/:id`. Every write (create, update, delete) needs `folder.manage` **and** `write` level on the rule's prefix (for an update that changes the prefix, on both); a rule the caller cannot see answers `404`, like a missing one (`TestFolderACL_AdminCannotDeleteHiddenRule`). The actor is not added automatically; the anti lock-out of §8.2 applies. Admin API: `GET/PUT/DELETE /admin/v1/vaults/{id}/folders` show subjects and counts, never note paths below the prefix (as built in E5: `GET` only). All audited (`folder.rule.create|update|delete`).

`POST /api/vaults/:vault/folders/rename {from, to}` needs `note.move` and `write` level on both paths, plus `folder.manage` with `write` level on every rule at or under `from`. In one transaction it moves the rules and every note the caller can write, re-keys notes entering a rule, writes tombstones and the audit action `folder.rename`, and answers `200 {notes, rules, rekeyed}` (`rekeyed` counts only rules the caller sees). Every destination path, and every moved rule's new prefix, is checked for `write` level before any collision check. Hidden content under a rule that would move → `403 folder_denied`; a rule or notes left hidden below `from` stay put and are not counted. Errors: `400 invalid_body`; `403 folder_denied`, `folder_declassify`, `forbidden`; `404 not_found` (nothing to move, the same for a folder holding only hidden notes); `409 folder_has_files` (attachments under a moving rule), `rule_exists`, `conflict`; `422 invalid_folder`. Clients use it for any folder move that touches a restricted folder; they fall back to note-by-note moves only when `GET …/folders` itself is missing (an older server).

### 8.10 Room for sealed books

- A sealed book already hides paths and content from the server; folder rules on a sealed book would be unenforceable metadata, so **v1 refuses folder rules on sealed books** (`409 sealed`).
- Later phase ("restricted folder = sealed sub-keyring", after LUMI-10 S7): a rule with `sealed_keyring_id` names a per-folder key generation chain wrapped only to the allow-list's members, using the Part B key hierarchy. The ACL rows stay the authority for *who* gets wrapped keys; the server still filters lists. No v1 table changes are needed beyond the reserved nullable column.

---

## 9. Authentication: OIDC and GitHub

### 9.1 Providers

- `identity_providers(id, slug, display_name, kind, issuer, discovery_url, client_id, client_secret_enc, secret_key_id, scopes, config, enabled, created_by, created_at, updated_at)`; `kind ∈ {oidc, github, saml}` (`saml` reserved, §18). `config` (JSONB) holds: `vendor` (`generic|entra|google|keycloak|authentik`; Entra rules of §9.6 and §10.5 apply only to `entra`), `allowed_email_domains`, `email_linking` (bool, default false), `jit` (bool, default false), `jit_unrestricted` (bool, default false), `allow_admin_login` (bool, default false, §9.10), `default_org_role` (`member`|`guest`), `groups_claim` (default `groups`), `allowed_tenants` (Entra), `hosted_domain` (Google `hd`), `allowed_orgs` (GitHub), `trust_idp_mfa` (default false; an admin sets it per `oidc` provider; forced false for `github`), `username_claim` (default `preferred_username`, used only for derivation).
- **JIT needs a restriction**: saving a provider with `jit: true` is refused (`422 jit_needs_restriction`) unless one of `hosted_domain`, `allowed_tenants`, `allowed_orgs`, `allowed_email_domains` is set, or `jit_unrestricted: true` is set with step-up (meant for single-tenant Entra and self-hosted IdPs whose every account belongs to the company). Vectors `sso/linking.json`, `go/sso.ValidateConfig`.
- Configured only through the admin API (`/admin/v1/providers`, §15) by server admins; no env variables per provider. `GET /api/auth/sso/providers` is public and returns a JSON array `[{id, slug, display_name, kind}]` of enabled providers only.

### 9.2 Flows

| Client | Flow |
|---|---|
| Web | Browser redirect: app → `GET /api/auth/sso/:id/start` → IdP → `GET /api/auth/sso/:id/callback` → app with a handoff code in the fragment → `POST /api/auth/device-links/redeem`. |
| Apple | Same, inside `ASWebAuthenticationSession` with `return_to = lumi://sso`; the redeem is the existing PKCE device-link redeem. |
| TUI | lumi device flow (§11); the browser part is the web flow. |
| Panel | `GET /admin/v1/sso/:id/start` through the BFF with its own redirect URI; the result is an `lps_` session only for a `server_admin` (§9.10). |

### 9.3 Start, callback, handoff

1. The app creates a PKCE verifier `v` (43–128 chars) and calls `GET /api/auth/sso/:id/start?client=web|apple&challenge=S256(v)&return_to=<allow-listed>[&link=1]`.
   - `return_to` MUST be one of: an origin in `LUMI_ALLOWED_ORIGINS` followed by `/` (web), or exactly `lumi://sso` (apple). Anything else → `400 return_to_invalid`.
   - Linking does not use this URL directly: the signed-in app calls `POST /api/auth/sso/:id/link-start {challenge, return_to}` (session authenticated within 5 minutes or with a step-up mark) and gets a single-use start URL (60 s) that carries the link binding; a browser navigation or `ASWebAuthenticationSession` cannot send headers (§10.2).
   - `start` is unauthenticated and writes a row: it is rate-limited per client IP (§11.2 defines the IP) to 20 per minute and globally to 600 per minute, and at most 1 000 live states exist.
2. The server stores `sso_states(state_hash, provider_id, nonce, pkce_verifier_enc, browser_binding_hash, return_to, client, client_challenge, link_user_id, created_at, expires_at = +10 min, used_at)`, sets `__Host-lumi_sso=<binding>` (random 32 bytes; Secure, HttpOnly, SameSite=Lax, **Path=/**, as the `__Host-` prefix requires), and answers `303` to the IdP's authorization endpoint with `response_type=code`, `client_id`, `redirect_uri` (fixed: `<public base URL>/api/auth/sso/<id>/callback`), `scope` (`openid email profile` plus configured), `state`, `nonce`, `code_challenge` (S256 of the server's own verifier), `code_challenge_method=S256`, `response_mode=query` (a `form_post` callback is a cross-site POST that would not carry the Lax cookie); for a step-up re-authentication also `prompt=login` and `max_age=300` (§13.4).
3. Callback: look up `state` by hash; it MUST exist, be unused, unexpired, and its binding MUST equal the cookie (constant-time). Otherwise: a static error page (`400`), **no redirect** (T11). Mark it used before anything else.
4. Exchange the code at the token endpoint with the server verifier (client authentication `client_secret_basic` or `client_secret_post`; `private_key_jwt` later). Validate the ID token (§9.5). Discard the access token after any userinfo or group call this request needs.
5. Resolve the account (§10). When the result is an email-link offer (§10.1 step 3), the callback redirects to `return_to#sso_error=link_confirm_required&sso_pending=<t>` (`t` is a row of `sso_link_tickets`); the app asks for the username and password and finishes with `POST /api/auth/sso/link/confirm {pending, username, password, verifier}`, which returns a session, or `401 mfa_required` with an `mfa_token` when the account has a factor (completed through `POST /api/auth/sso/mfa`). An account with an enrolled lumi factor goes through the lumi MFA step unless the IdP's MFA counts (§13.3): the callback redirects to `#sso_mfa=<mfa_token>&sso_methods=<m,…>`. A person who cancels at the IdP gets `sso_cancelled`. On success the server creates a handoff code: a device-link code (migration 0011 table, new `kind = 'sso'`, no issuer session), bound to the start's `client_challenge`, single use, 60 s. Redirect `303` to `return_to` + `#sso=<code>`; on a resolved failure, `return_to` + `#sso_error=<code>` with a code from §9.11.
6. The app calls `POST /api/auth/device-links/redeem {code, verifier: v, client, label}` (unchanged route) and gets an ordinary lumi session whose `client` is the app's kind and whose `auth_method` is `sso:<provider slug>`.

Callback responses carry `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, and clear `__Host-lumi_sso`.

### 9.4 GitHub adapter

- Not OIDC. Authorization `https://github.com/login/oauth/authorize` (or the configured GitHub Enterprise Server base) with `state` and PKCE, scopes `read:user user:email` plus `read:org` when `allowed_orgs` is set. Token exchange, then `GET /user` (subject = the numeric `id`, never `login`), `GET /user/emails` (the email used is the one with `primary: true` **and** `verified: true`, else none), and `GET /user/memberships/orgs/{org}` (`state: active`) for each `allowed_orgs` entry until one matches; group mapping values are `org/team-slug` from `GET /user/teams`.
- Issuer string for linking: `https://github.com` (or the GHES base URL). `trust_idp_mfa` is false.

### 9.5 ID token validation (exact)

All MUST hold, in this order; the first failure decides the error (`sso/idtoken.json` vectors):

1. Compact JWS, three parts, at most 64 KiB (else `malformed`); header `alg ∈ {RS256, ES256}` (`none`, `HS*`, `PS*` and anything else → `alg_not_allowed`).
2. Key: `kid` MUST be present and name a JWKS entry with a matching `kty`/`alg`; an unknown `kid` refreshes JWKS once (at most once per minute per provider); absent or still unknown → `unknown_kid`. Signature verifies, else `bad_signature`.
3. `iss` equals the provider's configured issuer exactly (Entra multi-tenant: §9.6), else `bad_issuer`.
4. `aud` (string or array) contains `client_id`, else `bad_audience`. If `aud` has more than one value, `azp` MUST be present; if `azp` is present it MUST equal `client_id`, else `bad_azp`.
5. `exp` > now − 60 s, else `expired`. `iat` ≤ now + 60 s and ≥ now − 10 min, else `bad_iat`. `nbf`, when present, ≤ now + 60 s, else `not_yet_valid`.
6. `nonce` equals the state's nonce (constant time), else `bad_nonce`. A nonce is usable once because the state is.
7. `sub` non-empty, at most 255 bytes, else `bad_subject`.
8. Provider restrictions (§9.6): `tid`, `hd`, email domain for JIT.

Discovery: the document's `issuer` MUST equal the configured issuer exactly; `jwks_uri`, `authorization_endpoint`, `token_endpoint` MUST be `https`. Discovery is cached 24 h and JWKS 1 h, both refreshed under the SSRF guard.

### 9.6 Provider specifics

- **Microsoft Entra ID.** Configure the tenant-specific issuer `https://login.microsoftonline.com/<tenant-id>/v2.0`. A multi-tenant app (`organizations`/`common`) is allowed only with a non-empty `allowed_tenants`: the issuer template `https://login.microsoftonline.com/{tenantid}/v2.0` is accepted when `{tenantid}` equals the token's `tid` and `tid ∈ allowed_tenants`; otherwise `tenant_not_allowed`. Entra does not send `email_verified`: an Entra email is treated as verified only when the token carries `xms_edov: true`. Groups: the `groups` claim carries object ids. On overage (`_claim_names.groups` present, no `groups` claim) the server calls Microsoft Graph `POST https://graph.microsoft.com/v1.0/users/{oid}/getMemberObjects` with an app-only token (client credentials, `GroupMember.Read.All`), **never** the URL in `_claim_sources`. If the call fails and the provider has mappings, the login fails `502 sso_groups_unavailable` (fail closed; nothing is changed).
- **Google.** Issuer `https://accounts.google.com`; when `hosted_domain` is set, the `hd` claim MUST equal it (`hd_mismatch`). `email_verified` is standard.
- **Keycloak, Authentik, other OIDC.** Generic. Group claims as configured (Keycloak paths like `/eng/backend` are matched as strings). On-premises IdPs on private addresses need `LUMI_SSO_ALLOWED_CIDRS`.

Restrictions (`tid`, `hd`, `allowed_orgs`, the email domain list when JIT relies on it) are checked on **every** login, before §10.1 step 1, so someone who left the tenant, domain or GitHub org stops signing in even with a linked identity.

### 9.7 Outbound requests

Discovery, JWKS, token, userinfo, Graph and GitHub API calls MUST use an SSRF-guarded client equivalent to `federation/netguard.go`: https only; IP resolved at every dial MUST be public unicast unless in `LUMI_SSO_ALLOWED_CIDRS`; no proxy; **no redirects** (a 3xx is an error); 5 s total timeout; response caps 512 KiB (discovery, userinfo, GitHub, Graph) and 256 KiB (JWKS).

### 9.8 Secrets

- `LUMI_SECRET_KEY` (base64 of 32 bytes) or `LUMI_SECRET_KEY_FILE`. Without it, saving a provider or enrolling TOTP is refused (`409 secret_key_missing`), and existing providers report `status: secret_unavailable` and refuse logins (fail closed).
- Each secret: AES-256-GCM, random 96-bit nonce, associated data `lumi-secret-v1|<table>|<row id>|<column>`; stored as `nonce || ciphertext` with `secret_key_id` = first 8 bytes of SHA-256 of the key.
- Rotation: set the new key and `LUMI_SECRET_KEY_PREVIOUS`; the server decrypts with either; `lumi-server secrets rotate` re-encrypts every row with the new key (audited); then remove the previous key.
- No API returns a secret: providers show `client_secret_set: true`. Logs redact `client_secret`, `code`, `state`, `id_token`, `access_token`, `refresh_token`, `device_code`, `user_code`, TOTP and recovery codes.
- Every session records `auth_method` (`password`, `sso:<slug>`, `device`, `device_link`) and `root_auth_method`, the method of the session it descends from (a device-flow or device-link session inherits its approver's or issuer's root), and its expiry is capped at its parent's. Sessions also carry `root_authenticated_at` (migration `session_auth_time`): stamped only by a password or SSO login, inherited by device-link and device-flow sessions; freshness gates read it, never `created_at`. SSO-rooted sessions expire after `sso_session_ttl` (default 7 days). Disabling or deleting a provider ends every session whose `root_auth_method` is that provider (`session.ended` feed event).

### 9.9 Test harness

E2 ships an in-process fake IdP (discovery, JWKS with rotation, authorization, token, userinfo, a Graph stub and a GitHub stub) used by unit and integration tests. No test reaches a real IdP.

### 9.10 Panel login by SSO

**Not built** (cut from E2): the panel signs in by password only.

The panel may offer SSO with its own registered redirect URI (`https://<panel host>/entrar/sso/retorno`, a BFF route that forwards `code` and `state` to `POST /admin/v1/sso/callback`). Same validation as §9.3–§9.5, with its own binding: the BFF sets `__Host-lumi_admin_sso` at start and passes the binding's hash with `code` and `state`; `state` rows carry `audience = admin`. Only providers with `allow_admin_login: true` are offered. **No JIT, no linking**: the identity must already be linked (and confirmed) to a user with `server_admin = true`, else `403 not_server_admin` and no session (brief decision 6). Claims never set `server_admin`. For server admins and for every step-up, `trust_idp_mfa` is ignored: an admin with an enrolled lumi factor must present it (`TestPanelSSO_IgnoresIdPMFAForAdmins`). Panel `lps_` sessions (`admin_tokens`) gain `auth_method` and `step_up_at` like `sessions` (§17).

### 9.11 Error codes

| Status | Code | When |
|---|---|---|
| 400 | `return_to_invalid`, `sso_state_invalid` | §9.3 |
| 401 | `sso_token_invalid` (`details.reason` = a §9.5 reason, vectors `sso/idtoken.json`) | validation failure |
| 403 | `sso_not_provisioned` | no linked account, JIT off or domain not allowed |
| 403 | `tenant_not_allowed`, `hd_mismatch`, `org_not_allowed` | §9.4, §9.6 |
| 403 | `account_disabled` is never sent: disabled accounts get `sso_not_provisioned` | no account-state oracle |
| — | `sso_cancelled` (fragment `#sso_error=` only) | the person cancelled at the IdP |
| 403 | `mfa_enrolment_required` (as `#sso_error=` on the callback, when no enrolment-only handoff can be issued) | §9.3 step 5 |
| 409 | `identity_in_use`, `link_confirm_required` | §10.2 |
| 409 | `secret_key_missing` | §9.8 |
| 502 | `sso_provider_unavailable`, `sso_groups_unavailable` | IdP unreachable, overage failure |

---

## 10. Accounts: linking, JIT, group mapping

### 10.1 Resolving an identity (vectors `sso/linking.json`)

Given a validated identity `(issuer, sub)` from provider `p`:

1. `external_identities` has `(issuer, sub)` (and the link is confirmed, §7.4) → that user. Disabled → `sso_not_provisioned` (§9.11). The password lockout (`locked_until`) does **not** block SSO or the device flow: it protects the password, which SSO does not use. Done.
2. A link flow is running (`link_user_id` in the state) → link to that user unless `(issuer, sub)` is linked elsewhere (`409 identity_in_use`) or that user already has an identity of `p` (`409 identity_in_use`). Audit `auth.sso.link`.
3. **Email offer**: when `p.email_linking` is true, the email is verified (§10.5), its domain (the part after the last `@`, lower-cased, exact match, no sub-domains) is in `p.allowed_email_domains`, exactly one active local account has that email (`users.email`, case-insensitive), and that account has no identity of `p` yet → answer `#sso_error=link_confirm_required&sso_pending=<t>` with a short-lived ticket (`sso_link_tickets`, single use, 10 min, bound to `(p, issuer, sub)`, the candidate and the start's challenge). The app asks for that account's **password** (and second factor when it has one) and calls `POST /api/auth/sso/link/confirm {pending, username, password, verifier, mfa?}`. Success links and signs in; failure counts toward the account's lockout. The offer never reveals the username; the person must type it with the password.
4. **JIT** when `p.jit` is true and every restriction passes (when `allowed_email_domains` is set, a verified email in it; `tid`, `hd`, GitHub org) → create the account (§10.3). Audit `auth.sso.provision`. JIT never attaches to an existing account, even one with the same email.
5. Otherwise `403 sso_not_provisioned`.

Never: link or match by username, `preferred_username`, `upn`, `name`, unverified email, or an email outside the allow-list. A server admin MAY pre-link an existing account with `POST /admin/v1/users/{id}/identities {provider_id, subject}` (step-up, audited); the link stays pending until the user confirms it (§7.4). It is the migration path for Entra accounts without verified emails.

### 10.2 Link and unlink (signed in)

- `POST /api/auth/sso/:id/link-start` from a fresh session → a start URL → step 2 of §10.1. Freshness = `root_authenticated_at` (§9.8) within 5 min, or a step-up mark.
- The callback never links. It returns `#sso_link=<code>` (`sso_pending_links`, single use, 10 min), and only the starting session completes it with `POST /api/auth/sso/link/complete {code, verifier}`.
- `GET /api/users/me/identities` lists `{provider, issuer, linked_at, last_login_at}` (never `sub` in full: last 4 characters). `DELETE /api/users/me/identities/:id` unlinks, refused (`409 last_sign_in_method`) when it is the account's only way to sign in (no usable password and no other identity).

### 10.3 JIT provisioning and usernames (vectors `sso/username.json`)

- Username derivation, first candidate that is at least 2 characters after normalisation: the `username_claim` value, then the email local part, then `name`, then `user`. Normalisation: Unicode lower-case → canonical decomposition (NFD) with combining marks (`Mn`) dropped → every run of characters outside `[a-z0-9._-]` becomes one `-` → trim `-`, `.`, `_` from both ends → cut to 32 bytes → trim again.
- Reserved names are never assigned: `admin`, `root`, `system`, `lumi`, `api`, `support`, `owner`, `null`, `anonymous`. This list is authoritative (the server has none today); it also binds local registration from E2 on. A reserved or taken candidate becomes `<candidate>-2`, `-3`, … (cutting the base so the result stays ≤ 32 bytes); at `-50` the login fails `409 username_exhausted`.
- Without an organization a JIT account gets no org role; with one it gets `p.default_org_role`.
- The new account: random unusable password (`users.password_set = false`), `email` and `email_verified_at` when verified and no active account already holds that email (else `email` stays NULL), `display_name` from `name`, org role `p.default_org_role` (else the org default), consent recorded as an SSO sign-in consent (§16.3). It is never `server_admin`.
- The username is chosen once; later logins never rename.

### 10.4 Group mapping (vectors `sso/mapping.json`)

- `group_mappings(id, provider_id, claim, value, group_id, created_by, created_at)`; unique `(provider_id, claim, value, group_id)`.
- On **every** SSO login with provider `p`: `want` = the set of groups whose mapping value appears (exact, case-sensitive) in the claim's values (string or array of strings; anything else is ignored). Then for every group: if in `want` and the user has no row → insert `member` with `idp_provider_id = p`; if in `want` and a manual row exists → set `idp_provider_id = p` (role unchanged); if not in `want` and the row has `idp_provider_id = p` → clear it, and delete the row when `manual` is false. Rows from other providers and manual rows are never removed. A row carries one provider mark: a row already marked by another provider keeps that mark (v1 simplification; the row then follows that provider).
- Mapping grants the group role **`member` only**. `owner`/`maintainer` are set by people (§4.3). Mappings never target org roles or `server_admin`.
- Changes run in one transaction and then §6.7 propagation (revocation within 5 s).
- Deleting a mapping clears the provider mark from rows of its group **only if no other mapping of the same provider targets that group** (then deletes the rows that are not manual), with propagation; otherwise the next login settles them (`TestSSO_DeleteMappingKeepsOtherMappingsRows`).

### 10.5 What counts as a verified email

`email_verified` is the JSON boolean `true` (a string `"true"` is not), or, for Entra, `xms_edov: true`; for GitHub, the primary email with `verified: true`. Anything else is unverified.

### 10.6 Local passwords

- Local password login stays. JIT accounts have no usable password; they can set one from account settings after a fresh SSO sign-in (≤ 5 min) when `password_login = enabled` (not built: cut from E2; an admin or `lumi-server user set-password` sets it meanwhile).
- `users.email` is new (nullable, unique case-insensitively among active accounts); only a verified IdP email or an admin sets it in v1 (no self-service email verification yet).

---

## 11. Device flow (TUI and CLI)

### 11.1 Endpoints

| Route | Auth | Body / answer |
|---|---|---|
| `POST /api/auth/device/code` | none | `{client: "tui"|"cli", label}` → `200 {device_code, user_code, verification_uri, verification_uri_complete, expires_in: 600, interval: 5}` |
| `POST /api/auth/device/token` | none | `{device_code}` → `200 {token, user, expires_at}` or `400 {"error": authorization_pending | slow_down | access_denied | expired_token | invalid_grant}` |
| `POST /api/auth/device/verify` | session (web) | `{user_code}` → `{client, label, created_at, requester}` (requester = truncated IP) or `404 invalid_user_code` |
| `POST /api/auth/device/approve` / `/deny` | session (web or apple only, else `403 client_not_allowed`), fresh as §10.2 | `{user_code}` → `204` |

`verification_uri` is the web app's `/#/dispositivo`; `verification_uri_complete` adds `?code=<user_code>`. Every device route answers `404` until an identity provider is configured. The MFA check on approval is not built (cut from E2).

### 11.2 Codes

- `device_code`: 32 random bytes, base64url; stored as SHA-256. `user_code`: 8 characters from `BCDFGHJKLMNPQRSTVWXZ`, shown as `XXXX-XXXX`; input is upper-cased and stripped of `-` and spaces; stored as SHA-256; unique among live codes.
- Expiry 600 s. At most 5 live codes per client IP; `POST /device/code` limited to 10 per minute per client IP and 300 per minute globally; `verify` limited per session (below), per approving user (10 failures per 10 min) and globally (1 000 failures per 10 min, then every verify is `429` for a minute).
- **Client IP.** Behind the production Tailscale userspace sidecar every connection comes from loopback, so per-IP limits and the IP shown to approvers would be meaningless. The client IP is the socket address, or, when that address is in `LUMI_TRUSTED_PROXIES`, the first untrusted hop of `X-Forwarded-For` (or `Tailscale-User-Login`'s node when the sidecar sets it). With no usable IP the per-IP limits fall back to the global ones and the approval page shows "origem desconhecida" instead of an address. The same rule serves §9.3 and the login rate limits.

### 11.3 State machine (vectors `device-flow/flow.json`, Go `spec/go/deviceflow`)

States: `pending`, `approved`, `denied`, `consumed`, `expired`. Events and answers:

| State | Event | Result |
|---|---|---|
| any live (`pending`, `approved`, `denied`) | `t ≥ expires_at` | → `expired` |
| `pending` | `poll` earlier than `last_poll + interval` | `slow_down`, `interval += 5` (stays `pending`) |
| `pending` | `poll` otherwise | `authorization_pending` |
| `pending` | `approve(user)` (the approving session authenticated or stepped up within 5 min) | → `approved` (bound to that user) |
| `pending` | `deny` | → `denied` |
| `approved` | `poll` (interval respected) | → `consumed`, answer `token` (a session for the approving user, `client` from the code, `auth_method: device`, `root_auth_method` and expiry cap from the approving session, §9.8) |
| `approved` | `poll` too early | `slow_down` (stays `approved`) |
| `denied` | `poll` | `access_denied`, → `consumed` |
| `expired` | `poll` | `expired_token` |
| `consumed` | `poll` | `invalid_grant` |
| unknown code | `poll` | `invalid_grant` |
| not `pending` | `approve` / `deny` | `404 invalid_user_code` (the page says the code is invalid or expired) |

`verify` with an unknown code counts one failure for the approving session. Once 5 failures fall inside the last 600 s, every `verify` (right or wrong) answers `429 rate_limited` with `Retry-After` and is not counted, until the oldest failure leaves the window (`device-flow/ratelimit.json`). `last_poll` is updated by every poll, including `slow_down`. User-code input is upper-cased with `-` and spaces dropped; any other character outside the alphabet makes it invalid (`device-flow/usercode.json`).

### 11.4 Approval page and phishing

The web page `/#/dispositivo` shows: "Entrar no <cliente> '<rótulo>'?", the request time and the truncated requester IP, and the warning "Só aprove se foi você quem pediu este código agora." The code from `verification_uri_complete` is prefilled but never auto-approved: approval is an explicit click ("Aprovar") with `Enter` never bound to it. The session that approves must satisfy the MFA policy (§13). Audit `auth.device.approve|deny|token`.

### 11.5 Clients

`lumi login --sso <server>` (and `lumi login` when `/api/info` `password_login` is `admin_only` or `disabled`) runs the flow, shows the user code and the URL (and a QR code when the terminal supports it), polls at `interval`, and stores the session in `tokens.yaml` as today.

---

## 12. Password login policy and lock-out safeguards

- Policy `password_login ∈ {enabled, admin_only, disabled}` in `server_settings` (SPEC-ADMIN §3.9 registry row; editable, live). `admin_only`: only `server_admin` accounts may sign in by password (the break-glass path stays usable). `disabled`: nobody signs in by password on `/api/auth/login`; the admin panel's password login follows `admin_only` semantics regardless (server admins keep it) unless the CLI disables it.
- Moving away from `enabled` MUST be refused (`409 sso_admin_required`) unless the request comes from a server-admin session whose own `auth_method` is `sso:<p>` with `p` enabled, and at least one other server admin or org owner has an identity linked to an enabled provider (two people can still get in).
- Disabling or deleting the last enabled provider while `password_login ≠ enabled` is refused (`409 last_provider`). Disabling any provider shows how many accounts would lose their only sign-in method.
- **Break-glass (CLI on the host, audited `cli.*`)**: `lumi-server policy set password_login enabled`, `lumi-server user set-password <user>`, `lumi-server user mfa-reset <user>`, `lumi-server admin grant <user>` (exists). These never go through HTTP. `TestCLI_BreakGlassRestoresPassword` covers them.
- Login refusals keep SPEC.md's rules: a password login refused by policy answers the generic `401 invalid_credentials` (no policy oracle) and never increments `failed_logins` (a policy-refused attempt cannot lock an SSO user out), and `GET /api/info` publishes `password_login` and the providers list so clients choose the right screen.

---

## 13. Multi-factor authentication

### 13.1 Factors

- **TOTP** (RFC 6238): SHA-1, 6 digits, 30 s step, accepted window ±1 step; the secret (20 random bytes) is encrypted with `LUMI_SECRET_KEY` (§9.8); the factor row stores `last_step`, and a code for a step ≤ `last_step` is refused (replay).
- **WebAuthn / passkeys** (not built in E4): registration and assertion per WebAuthn Level 2; RP ID = the web app's registrable host; user verification `required` for server admins and for step-up, `preferred` otherwise; sign counters checked when non-zero.
- **Recovery codes**: 10 codes of 10 characters (`[a-z0-9]`, shown grouped `xxxxx-xxxxx`), generated at first enrolment and on demand (regenerating voids the old set), stored as SHA-256, each single use.

### 13.2 Policy

`mfa ∈ {off, optional, required, required_for_admins}` in `server_settings`; default `optional` once an organization exists and `off` without one (no change for existing servers). `off` only means "never required": users may enrol factors whenever `LUMI_SECRET_KEY` is set, and an enrolled factor is always asked. `required_for_admins` covers server admins and org owners/admins.

### 13.3 Login

- A password login of an account with a factor (or that the policy requires to have one) answers `401 {"error":"mfa_required","mfa_token":"lmf_…","methods":["totp","webauthn","recovery"]}`; `POST /api/auth/mfa/verify {mfa_token, method, code | assertion}` finishes it. `mfa_token`: single use, 5 min, bound to user and client; 5 wrong codes kill it, and each wrong code counts toward the account lockout (SPEC.md). At most 10 codes per account per 15 min. Errors: `invalid_code`, `invalid_mfa_token`, `no_factor`, `mfa_required_by_policy` (removing the last factor when the policy requires one).
- **Enrolment, not lock-out**: when the policy requires a factor the account lacks, the login succeeds with an **enrolment-only session** (`restricted: "mfa_enrolment"`) that may only call `/api/users/me`, `/api/auth/mfa/*` enrolment routes and logout. Everything else answers `403 mfa_enrolment_required`. An enrolment-only session lasts 1 h and does not slide. Adding a factor to a full session needs a fresh step-up. Clients show the enrolment screen.
- **SSO**: the IdP's MFA counts when the provider's `trust_idp_mfa` is true (never `github`) and the ID token's `amr` (an array of at most 16 strings, compared exactly) contains `mfa`, `otp`, `hwk`, `fido` or `sc`, or `swk` together with another value. Otherwise, if the user has a factor, the callback issues no session and redirects to `#sso_mfa=<mfa_token>&sso_methods=<m,…>` (single use, 5 min, 5 wrong codes per challenge, counted toward the account lockout); `POST /api/auth/sso/mfa {mfa_token, method, code}` returns `{sso: <handoff code>}`, redeemed with the original PKCE verifier, and the session keeps the SSO lineage. If the policy requires a factor the user lacks, the handoff yields an enrolment-only session (`device_link_codes.restricted`, migration 0025). `link/confirm` answers `401 mfa_required` and links nothing until the factor passes.
- The TUI accepts TOTP and recovery codes at a password login; WebAuthn-only accounts sign in to the TUI through the device flow (§11), where the browser does WebAuthn. A policy can therefore require WebAuthn without stranding TUI users.

### 13.4 Step-up

SPEC-ADMIN §7.3 step-up (`POST /admin/v1/confirmations`) asks, for an `lps_` session, the password **and** a factor when the admin has one (WebAuthn with user verification or TOTP). The public API's privilege actions (org self-add, group self-join, provider-sensitive grants, password set after SSO, device approval) use `POST /api/auth/step-up {password | mfa}` or a **fresh SSO re-authentication** (`GET /api/auth/sso/:id/start?step_up=1`, with `prompt=login` and `max_age=300`, the ID token's `auth_time` at most 5 minutes old and its `sub` equal to the session user's linked identity) → a 5-minute step-up mark on the session (`sessions.step_up_at`). An account with an enrolled factor must present it on every path. SSO-only accounts therefore always have a step-up path (`TestStepUp_SSOReauth`). The panel's §7.3 confirmations accept the same SSO re-authentication through the BFF for SSO-only admins.

- A privilege action on the public API without a fresh step-up answers `428 {"error":"step_up_required"}`. The client calls `POST /api/auth/step-up {password}` (wrong password `401 invalid_credentials`; after 5 wrong passwords per user in 15 minutes `429 rate_limited`; these do not count toward the login lockout of §12), which answers `{expires_at}`, and retries within 5 minutes.
- Step-up works with the password alone when the account has no factor or the server has no `LUMI_SECRET_KEY`.
- Step-up marks persist on the session rows (`sessions.step_up_at`, `admin_tokens.step_up_at`, migration `enterprise_mfa`) and survive a restart.
- Panel: `POST /admin/v1/step-up {password, method?, code?}` → `{expires_at}`; `401 invalid_credentials|mfa_required|invalid_code`; `409` for an `lpa_` token (SPEC-ADMIN §7.3).

### 13.5 Recovery and resets

Lost factors: recovery codes; else a server admin resets the user's factors (`POST /admin/v1/users/{id}/mfa/reset`, step-up, audited, ends the user's sessions); the last server admin uses `lumi-server user mfa-reset` on the host.

---

## 14. Federation v2

### 14.1 What stays

Per-book links, Ed25519 server keys, the signed control state, `NetPolicy`, revocation notices, mirrors and publish mirrors (`SPEC-ESPELHO-SELADO`) all stay. `LUMI_FEDERATION_OPERATORS` stays the fallback for linking with untrusted peers. Org trust is an **additional, optional** layer (brief decision 10).

### 14.2 Trusted servers

- `trusted_servers(id, url, public_key, key_fingerprint, org_name, trust_level, ceiling, allowed_subjects, expires_at, approved_by, approved_at, previous_key, previous_key_until, revoked_at)`.
- An org admin approves a peer once (step-up) after comparing the key fingerprint out of band (the panel shows both sides' fingerprints as 8 groups of 4 hex characters). `trust_level`: `link` (book Admins with `vault.federate` may create and accept links with this peer without an operator) or `link_groups` (also `group@peer` subjects).
- `ceiling`: a capability set; every link with the peer is clamped by it on top of the per-link ceiling (e.g. a partner server that may only read). `allowed_subjects`: patterns `user@peer`/`group@peer` (`*` wildcard on the local part) that may appear in grants; default all.
- `expires_at`: at expiry links with the peer **pause** (not revoke) until renewed; audited.

### 14.3 Groups across servers

- A grant subject `remote_group` with `subject_ref = "<slug>@<peer url>"` (and folder ACL rows likewise) is allowed only with a `link_groups` trust. Home signs it in the control state; the follower resolves `slug` against **its own** groups for its local users. Home trusts the follower's membership claim for that peer's groups only; the per-link and trust ceilings bound the damage (T15).
- Frames from a follower carry the acting local user (`username@follower`) in a v3 frame header; home checks that user's capabilities and folder levels per frame, bounded by the link ceiling, and drops and audits (`federation.peer_denied`) anything else. This finishes G3 for replica links (the per-link ceiling already shipped, `SPEC-ESPELHO-SELADO` implementation notes).

### 14.4 Keys and revocation

- **Rotation**: a peer announces `lumi-federation-rotate-v1|<url>|<new key>|<not_before>` signed by its pinned key; both keys are accepted for a 7-day overlap, then the old one is dropped. A new key **not** signed by the pinned one is refused and shown to org admins for a manual re-pin (step-up, audited `federation.trust.repin`).
- **Revocation** of a trust (or of a link): send the signed revoke notice, mark links `severed`, close live relay sessions **within 5 s**, audit. Replayed control states are refused by `seq` monotonicity and signature (existing).

### 14.5 Folder ACL across a link

Until E6 ships, restricted notes cross **no** link (replica, mirror or publish) and home drops, and audits as `federation.peer_denied` cause `folder`, every follower frame that creates, edits, moves or deletes a note under a restricted prefix. From E6: home sends a note on a link only if some subject of that peer (`user@peer`, `group@peer`) may read its path (§8.3); folder rules for the paths it sends travel in the signed control state; the follower enforces them per local user with §8.4. A move into a restricted folder is sent as a delete on links that lose the note. Mirrors behave like replicas clamped to read; publish mirrors never carry restricted folders.

### 14.6 Admin

Per-link audit and health in the panel: frames in/out, last frame time, denied frames by cause (`ceiling`, `folder`, `trust`), lag, pending deletes; `GET /admin/v1/trusted-servers`, `POST` (approve), `PATCH`, `DELETE` (revoke), `POST /…/{id}/repin`.

---

## 15. Admin API and panel additions

### 15.1 Routes (`/admin/v1`, same auth, cursor paging, `{"error","detail"}`; every call audited)

| Area | Routes |
|---|---|
| Org | `GET/POST/PATCH/DELETE /org`, `GET /org/members`, `PATCH /org/members/{user}` |
| Groups | `GET/POST /groups`, `GET /groups/tree`, `GET/PATCH/DELETE /groups/{id}`, `GET/PUT/DELETE /groups/{id}/members[/{user}]`, `POST /groups/{id}/parent`, `GET /users/{id}/groups` |
| Books | `GET/PUT/DELETE /vaults/{id}/grants[/{grant}]`, `GET/PUT/DELETE /vaults/{id}/folders[/{rule}]`, `POST /vaults/{id}/self-add`, `PATCH /vaults/{id}` (`kind`, `read_only`) |
| Access | `GET /access/matrix?user=|group=|vault=` → rows `{user, vault, level, via, ceilings}` (no content, no paths) |
| Providers | `GET/POST /providers`, `GET/PATCH/DELETE /providers/{id}`, `POST /providers/{id}/test` (dry run: discovery, JWKS, a login in a popup through the BFF, shows the claims it would map, creates nothing), `GET/PUT/DELETE /providers/{id}/mappings[/{m}]`, `POST /users/{id}/identities`, `DELETE /users/{id}/identities/{iid}` |
| MFA | `POST /users/{id}/mfa/reset` |
| Federation | `GET/POST /trusted-servers`, `PATCH/DELETE /trusted-servers/{id}`, `POST /trusted-servers/{id}/repin` |
| Policies | `server_settings` rows (SPEC-ADMIN §3.9): `password_login`, `mfa`, `sso_session_ttl` (1 h–30 d, default 7 d), `audit_retention_days` (30–3650; stored in `organizations.audit_retention_days`, `GET/PUT /admin/v1/policies/audit_retention_days`, `409 org_required` without an organization), `org.default_role`, `allowed_email_domains` (informational, used by providers that opt in) |

- Changes that can give the actor access need a person: `PUT/DELETE /groups/{id}/members/{user}`, `PUT /vaults/{id}/grants` and `POST /vaults/{id}/self-add` require an `lps_` panel session; an `lpa_` token gets `403 session_required`, so a self-join or a grant to one's own group is always attributed, audited and announced (§4.3, T5).
- The organization can also be set up and inspected from the host with `lumi-server org create` and `lumi-server org show` (§3.1).

### 15.2 Step-up required

Org create/delete, org owner/admin role changes, group delete and re-parent, any grant of a role containing `*`, `members.*`, `roles.*`, `vault.*`, `folder.manage` or `book.kind`, any change to an IdP-managed group's grants with such roles, folder rule create/delete, self-add, provider create/update/delete/enable/disable, mapping changes, identity pre-link/unlink, MFA reset, `password_login`/`mfa` policy changes, trust approve/revoke/repin.

### 15.3 Panel pages (E3)

`organizacao`, `grupos` (tree with re-parent, members, grants, IdP badge), `acesso` (users × books matrix with the reason chain, filter, CSV), `provedores` (CRUD, mapping table, "Testar login"; secrets shown only as "definido"), `politicas` (password login, MFA, session TTLs, retention, default role). Keys in SPEC-KEYMAP §4.14. As built in E3, the provider create/edit and policies pages stay hidden until their admin routes exist.

---

## 16. Audit and LGPD

### 16.1 Audit actions (new)

`org.create|update|delete`, `org.member_role`, `org.self_add`, `group.create|update|delete|reparent|self_join`, `group.member_add|member_remove|member_role`, `group.idp_sync` (counts only), `grant.create|update|delete`, `vault.kind_change`, `vault.read_only`, `vault.owner_auto_transfer`, `folder.rule.create|update|delete`, `auth.sso.login|login_failed|provision|link|unlink`, `auth.device.code|approve|deny|token`, `auth.mfa.enrol|remove|verify_failed|reset`, `admin.user.identity_prelink|password_set` (with the user notice of §7.4), `auth.step_up`, `policy.set` (old and new value), `idp.create|update|delete|test`, `idp.mapping.create|delete`, `secrets.rotate`, `federation.trust.approve|update|revoke|repin|expire`, `cli.*` (break-glass). Payloads hold ids, names, provider slugs, counts and reasons; never codes, tokens, secrets, claims beyond the subject's last 4 characters, note titles or paths.

### 16.2 Retention, exports, access history (E7)

- `audit_retention_days`: without an organization the existing `LUMI_AUDIT_RETENTION_DAYS` (default 90) stays authoritative; once an organization exists `organizations.audit_retention_days` applies (prefilled **365**, range 30–3650), edited with `GET/PUT /admin/v1/policies/audit_retention_days` (`409 org_required` without an organization). `access_history` follows the same retention.
- The prune is opt-in: it runs only when the operator sets `LUMI_AUDIT_PRUNE=on`, whatever the retention source (env, or the organization's `audit_retention_days`). Otherwise nothing is deleted and the server logs once at boot that the prune is disabled. When enabled it runs nightly in batches of 10 000 rows and writes `audit.prune {before, rows}` and `access_history.prune {before, rows}`. The `access_history` prune compacts what it removes into `baseline` rows, so replays stay correct.
- Audit export: `GET /admin/v1/audit/export?format=csv|ndjson`, SPEC-ADMIN §2.6, same filters and caps, itself audited; `ip_hash` is a per-export salted SHA-256.
- `access_history(id, at, actor_id, vault_id, subject_kind, subject_id, role_name, change, via)` is appended in the same transaction as every change to `vault_members`, `book_grants`, `group_members`, `groups.parent_id`, group create/delete, book kind, `org_members` and folder ACL rows. "Who had access to book X on date Y" replays it (`GET /admin/v1/access/history?vault=&at=`, `at` an RFC 3339 instant or a `YYYY-MM-DD` UTC day): `404` for a deleted book, `409 book_kind` when the book is or was personal in the window, `409 history_unavailable` with `history_starts_at` when the window ends before the history starts. On user erasure `actor_id` and `subject_id` of that user are set to NULL and the row is kept (as `audit_log`).

### 16.3 Data subject rights

- Export (`GET /api/users/me/export`, SPEC-ADMIN §2.9) adds: linked identities (provider, issuer, linked dates; no tokens), group memberships with sources, org role, MFA factor metadata (kind, name, created, last used; never secrets), access history rows about the user, consents.
- Erasure deletes `external_identities`, MFA factors, recovery codes, group memberships, org membership, pending device codes and SSO states of the user; personal books follow the existing sole-owner rules.
- First SSO sign-in records a consent row (`user_consents`, `kind = sso`, provider slug, ToS/privacy versions) and shows the operator's notice; data minimisation: the server stores `issuer`, `sub`, the verified email and display name, never the raw ID token or group claims (only the resulting memberships).
- Org admins never see per-note data of anyone; the access matrix shows levels and sources only.

---

## 17. Tables and migrations

Numbers are assigned at merge by order (`scripts/check-migrations.sh`): `0020_enterprise_org`, `0021_enterprise_sso`, `0022_enterprise_mfa`, `0023_enterprise_retention`, `0024_session_auth_time`. Each wave ships its migration with an exact `down`.

| Migration (name) | Wave | Contents |
|---|---|---|
| `enterprise_org` | E1 | `organizations` (singleton), `org_members`, `groups`, `group_members`, `book_grants`, `access_history`; `vaults.kind` (default `standard`), `vaults.owner_group_id`, `vaults.read_only` (default false); `vault_members.invited_by` and `invites.invitee_user_id` (LUMI-21, LUMI-26, §2). `vaults.archived_at` comes from SPEC-ADMIN A3 if not merged first (whoever merges first owns it). |
| `enterprise_sso` | E2 | `identity_providers` (incl. reserved `saml_metadata_xml`, `saml_entity_id`, `scim_enabled` NULL/false), `external_identities` (unique `(issuer, subject)`), `group_mappings`, `sso_states`, `device_codes`; device-link codes gain `kind` (`device`|`sso`) and a nullable issuer; `sessions.auth_method`, `sessions.root_auth_method`, `sessions.parent_ref`; `admin_tokens.auth_method`; `external_identities.confirmed_at` (pending pre-links); `users.email`, `users.email_verified_at`, `users.password_set` (default true), `users.scim_external_id` (reserved, NULL); `sso_link_tickets`; `server_settings` (created here). |
| `enterprise_mfa` | E4 | `mfa_factors`, `recovery_codes`; `sessions.restricted`, `sessions.step_up_at`, `admin_tokens.step_up_at`; `account_notices`. |
| `enterprise_retention` | E7 | prune indexes; `access_history` records group create/delete and book kind; `seed` rows for access facts older than the history. |
| `session_auth_time` | E2 fix | `sessions.root_authenticated_at` (also on device-link and device codes); `sso_pending_links`; `sso_states.link_session_ref`. |
| `enterprise_folders` | E5 | `folder_rules` (incl. reserved `sealed_keyring_id`), `folder_acl`; `note_tombstones.reason` (`deleted`|`hidden`|`rekeyed`), `note_tombstones.old_path`, `note_tombstones.new_id`. |
| `enterprise_federation` | E6 | `trusted_servers`; grant and ACL `remote_*` subjects become usable. |

Env added by E2–E7: `LUMI_SECRET_KEY[_FILE]`, `LUMI_SECRET_KEY_PREVIOUS` (one keyring for SSO and MFA, `internal/secretbox`), `LUMI_SSO_ALLOWED_CIDRS`, `LUMI_TRUSTED_PROXIES`, `LUMI_WEB_BASE_URL`, `LUMI_MFA_POLICY`, `LUMI_AUDIT_PRUNE`.

---

## 18. Reserved: SAML 2.0 and SCIM 2.0 (not in v1)

- Routes reserved (they answer `404` until built and MUST NOT be used for anything else): `GET /api/auth/saml/:id/metadata`, `POST /api/auth/saml/:id/acs`, `/scim/v2/Users`, `/scim/v2/Groups`, `/scim/v2/ServiceProviderConfig`.
- Columns reserved: `identity_providers.kind = 'saml'`, `saml_metadata_xml`, `saml_entity_id`, `scim_enabled`; `users.scim_external_id`. SAML will resolve accounts through the same `external_identities (issuer = entity id, subject = NameID persistent)` and §10 rules; SCIM will write `org_members`, `group_members` (with a `scim` source) and disable accounts.

---

## 19. Rollout waves

Each wave is shippable alone, keeps §2, and carries its tests from §1.4.

| Wave | Content | Acceptance |
|---|---|---|
| E0 | This spec, amendments, vectors (`access`, `sso`, `device-flow`), Go reference | Review section below; `spec/go` green; no product code. |
| E1 | `enterprise_org`; `internal/orgs`, `internal/groups`; resolver (§6) behind `capguard.Resolver` and the federation-aware resolver; `access` payloads; grants routes; kinds; personal-book metadata only for admins; propagation (§6.7); admin org/groups/grants/matrix routes | `TestCompat_NoOrgGolden` passes; a user in a sub-group of a group granted Editor edits; the same user via a Viewer grant gets WS `4403` and REST `403`; deleting the group removes access and closes sockets within 5 s; matrix within 300 ms for 5 000 users; resolver passes `access/*.json`; p99 < 1 ms warm. |
| E2 | `enterprise_sso`; `internal/sso` (OIDC, GitHub, SSRF guard, secrets); JIT and mapping; device flow; `password_login` safeguards; admin provider routes; `deploy/README.md` callback note (`https://lumi-api.taildfba5.ts.net/api/auth/sso/<id>/callback`) | Fake Entra-like IdP: a new user signs in on the web, gets an account and mapped groups; a changed group claim updates grants on the next login; password login can be disabled only per §12; `lumi login --sso` completes; all `sso/*.json` and `device-flow/*.json` vectors pass. |
| E3 | Panel pages, `admin.*` keys (§15.3, SPEC-KEYMAP §4.14), step-up wiring | Every E1/E2 route reachable from a page; keyboard-only run of each page; Reduce Motion; hooks tests; Playwright at 390 and 1280 px against a mock API; adds the `admin` rows and cases for the five keys to `spec/vectors/keymap` (marker `ENT`) together with the runner change that honours `change` markers, then makes them gating. |
| E4 | `enterprise_mfa`; TOTP, WebAuthn, recovery, policy, step-up with factors; clients' enrolment screens | RFC 6238 vectors; replay; brute force; recovery single use; policy matrix incl. enrolment-only sessions; Opus review of the server diff. |
| E5 | `enterprise_folders`; the visibility filter on every §8.5 surface; opaque ids and re-keys; `/changes` `reason`; `4410`; rule routes; no restricted note on any federation link until E6. Ships only after the web and Apple `4410`/`reason` handling (§8.8) | `TestFolderACL_LeakMatrix` over every §8.5 row with timing-neutral 404s; route lint; moves in/out; folder rename; links and transclusion to hidden notes unresolved; search snippets and counts; Opus review. |
| E6 | `enterprise_federation`; trust, rotation, remote groups, per-frame attribution, folder ACL across links, revocation within 5 s | Two-server suite: group grant crosses; revoked peer cut within 5 s; rotation with overlap; forged and replayed control state refused; restricted notes never sent to unentitled peers; Opus review. |
| E7 | Retention setting and prune summary, NDJSON export, `access_history` report, LGPD export/erase additions | Export contains no content; history answers "who on date Y" for grants, groups and org changes; prune summary row. |
| E8 | Clients: SSO buttons, device-flow screen, access chip and read-only seal ("via grupo …"), group books on Início, restricted-folder lock and "sem acesso", groups in Pessoas, identities and MFA in settings; `4410` handling | Same keymap everywhere; pt-BR/en parity; web `shell.js` ≤ 180.4 KB with new code in lazy chunks; Reduce Motion; TUI goldens; replicas dropped on folder loss. |

Dependency: E0 → E1 → (E3, E5, E6, E7, E8-access); E8's `4410`/`reason` handling (web, Apple) → E5; E0 → E2 → (E3 providers, E8-sso); E0 → E4. E5 lands before any sealed-book work touches paths.

---

## 20. Status

| Piece | State |
|---|---|
| This spec, amendments, vectors, Go reference (E0) | done 2026-12-14 (review below) |
| E1 | done 2026-12-14 |
| E2 | done 2026-12-14; cut: panel SSO (§9.10), MFA check on device approval (§11), setting a password after SSO (§10.6) |
| E3 | done 2026-12-14; provider create/edit and policies pages hidden until their routes exist |
| E4 | done 2026-12-14: TOTP and recovery codes; WebAuthn not built |
| E5 | done 2026-12-15 (migration `0026_enterprise_folders`, Opus review: two leaks found and fixed before deploy); not done: admin `PUT`/`DELETE` folders and the managers route |
| E6 | not started |
| E7 | done 2026-12-14 |
| E8 | partial 2026-12-14: web, Apple, TUI have `4410` + `reason`, the access seal, group books, SSO buttons, the TUI device flow; 2026-12-15 (v0.4.7, v0.4.8): MFA in settings, restricted-folder lock and "sem acesso", folder rename through the server route; not done: panes following a re-key on the web, identities in settings |

---

## 21. Decisions

**Owner decisions (2026-12-07, settled):**

- **O1 Tenancy:** one organization per server. Federation covers several companies.
- **O2 Personal books:** org and server admins see metadata only; no break-glass in v1.
- **O3 "Pastas com segredo":** a server-enforced ACL now; operator-proof secrecy only through sealed books later; the ACL schema reserves `folder_rules.sealed_keyring_id` (§8.10).

**Adopted defaults (brief §4, all accepted by the owner on 2026-12-07):** OIDC generic plus a GitHub adapter, SAML/SCIM later (§9, §18); local password stays, disable only with an SSO admin and CLI break-glass (§12); link by `(issuer, sub)`, email only verified + allow-listed + password (§10.1); depth 5, union then ceilings, no deny rules except restricted folders (§4, §6); org roles `owner/admin/member/guest`, org admins never read content (§3, §7); panel SSO only for existing server admins (§9.10); lumi's own device flow (§11); MFA policy values and TOTP + WebAuthn with the TUI on TOTP or the device flow (§13); secrets under `LUMI_SECRET_KEY`, refusal without it (§9.8); federation v2 additive, `LUMI_FEDERATION_OPERATORS` stays (§14); audit retention 365 (30–3650) once an org exists (§16.2); Tailscale callback URL documented in E2 (§19).

**Interpretations made by this spec (recorded so a later reader can revisit them):**

1. "Highest role" is computed as the **union** of the applicable roles' capabilities (§6.3).
2. There is no per-grant read-only flag; a read-only grant is a grant of `Viewer`, and the brief's `vaults.read_only_default` is the book-wide `vaults.read_only` (§6.1, §6.4).
3. Stored ACL levels are `read`/`write`; `none` is the computed default of a restricted folder (§8.2). Nested rules narrow (§8.3). The owner of a `standard`/`personal` book is on every allow-list; on `group`/`org` books nobody is implicitly, and a rule keeps at least one live `write` row (anti lock-out).
4. Owners of the owning group hold Admin on a group book; owners of ancestor groups do not (§6.2).
5. `personal` books are owner-only; sharing converts them to `standard` (§5.4).
6. Notes in restricted folders get opaque ids to remove the id-collision oracle (§8.7).
7. New close code `4410 access_lost` instead of reusing `4404`, because a deleted note may become a conflict copy and a hidden one must not (§8.8).
8. Org-admin powers are exercised through `/api/org/*` and `/api/groups/*`; the panel stays server-admin-only (§3.2).
9. Grant coverage: wildcard entries are structural and owner-only; exact entries are checked against the actor's effective set (§6.1). Invites and role changes keep today's check.
10. SSO, MFA and the device flow work without an organization; new payload fields appear only with one (§2).
11. The admin panel's `admin.*` rows for the enterprise pages land with E3, not E0 (SPEC-KEYMAP §4.14), because the panel's runner does not honour `change` markers yet.

---

## Review

An independent reviewer (2026-12-14) read this spec, the amendments, the vectors and the Go references against the brief, without the author's notes. It found 36 issues: 8 high, 20 medium, 8 low. All are resolved below; none needed an owner decision beyond O1–O3.

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 1 | High | A server admin could read a personal book by setting the owner's password or pre-linking an identity. | §7.4: pre-links stay pending until the user confirms them; every admin credential action ends sessions and notifies the user; T4 extended; residual R8. Tests `TestAdmin_PrelinkNeedsUserConfirm`, `TestAdmin_CredentialResetNotifiesUser`. |
| 2 | High | Org admins could reach group books and folders by joining a group, with no self-add controls. | §4.3 self-join: step-up, audit `group.self_join`, notices; T5 extended; `TestGroups_AdminSelfJoinAuditedAndNotified`. |
| 3 | High | JIT on an unrestricted provider is open signup. | §9.1: JIT needs a restriction or a stepped-up `jit_unrestricted`; `422 jit_needs_restriction`; T27; `go/sso.ValidateConfig`; 3 new `linking.json` cases. |
| 4 | High | `GET /admin/v1/audit` already returns note paths and titles, contradicting §7.1. | §7.1: E1 strips paths, titles and ids from admin audit responses and exports; `TestAdmin_AuditPayloadHasNoPaths`. |
| 5 | High | `__Host-` cookie with `Path=/api/auth/sso` is invalid; `form_post` would drop the Lax cookie. | `Path=/`; `response_mode=query` pinned (§9.3, T12). |
| 6 | High | SSO-only accounts had no step-up path; panel `lps_` sessions had no step-up fields. | §13.4 fresh SSO re-authentication (`prompt=login`, `max_age=300`, `auth_time`); `admin_tokens.auth_method/step_up_at` (§17); `TestStepUp_SSOReauth`. |
| 7 | High | The five `admin` keymap rows would fail the panel runner, which ignores `change` markers. | Rows and cases removed from `spec/vectors/keymap`; the allocation stays normative in SPEC-KEYMAP §4.14 and the rows land in E3 with the runner change (§19, interpretation 11). |
| 8 | High | A hidden note's `404` looks like a deletion and turns unsent edits into a visible conflict copy; old web clients reconnect on `4410`. | `/changes` `deleted.reason` (`deleted|hidden|rekeyed`); clients read it before copying (§8.8, CRDT §5 corrected); E5 ships only after client handling (§19); residual R9. |
| 9 | Med | Existing title-id notes in a newly restricted folder kept their oracle ids. | §8.7: rule creation and widening re-key existing notes. |
| 10 | Med | Re-key mechanics undefined. | §8.7: frontmatter `id`, same epoch, tombstone `rekeyed` + `new_id`, close `4404` reason `rekeyed`. |
| 11 | Med | Rule update/delete lacked a level check. | §8.9 and SPEC.md: every write needs `write` level; hidden rule is `404`; `TestFolderACL_AdminCannotDeleteHiddenRule`. |
| 12 | Med | Parent rename/delete by an outsider was undefined. | §8.8: acts on visible notes only; `TestFolderACL_ParentRenameLeavesHiddenSubtree`. |
| 13 | Med | Conversion to personal too permissive. | §5.4: only from `standard`, no invites, rules or tokens. |
| 14 | Med | Automatic owners of group/org books inherited every restricted folder. | §8.3: owner implicit only on `standard`/`personal`; anti lock-out rule and admin manager route (§8.2); Go `FolderLevel` and `resolve.json` updated. |
| 15 | Med | Expanding wildcards in grant coverage changed behaviour and let roles reach future capabilities. | §6.1: wildcards structural and owner-only; exact entries against the effective set; invites unchanged; Go `AuthorizeGrant` and 3 new `grants.json` cases. |
| 16 | Med | Panel SSO lacked a BFF binding and trusted IdP MFA for admins. | §9.10: `__Host-lumi_admin_sso`, `allow_admin_login`, `trust_idp_mfa` ignored for admins. |
| 17 | Med | Derived sessions outlived their SSO root. | §9.8 `root_auth_method` and parent expiry cap; device approval needs recent auth (§11); T28. |
| 18 | Med | Per-IP limits meaningless behind the Tailscale sidecar. | §11.2 client-IP rule (`LUMI_TRUSTED_PROXIES`), per-user and global verify limits. |
| 19 | Med | Linking via a header on a browser navigation is impossible; MFA/confirm handoff undefined. | `POST …/link-start`; `#sso_pending` handoff to `link/confirm` or `mfa/verify` (§9.3). |
| 20 | Med | Password lockout blocked SSO; policy refusals could lock users. | §10.1, §12; Go `Resolve` and `linking.json` (locked user signs in by SSO). |
| 21 | Med | Restricted notes could cross federation between E5 and E6. | §8.5, §14.5, T23: no link carries them until E6; follower frames dropped. |
| 22 | Med | §8.5 missed revert, op replays, AI confirmations, guest grant listing. | Rows added; §6.1 guest listing. |
| 23 | Med | §2 and §5.5 disagreed on new fields without an org. | No new fields without an org (§2, §5.5). |
| 24 | Med | SSO/MFA availability without an org unclear. | §2 and §13.2: they work without an org. |
| 25 | Med | Org deletion left groups and grants dangling. | §3.1 `409 org_in_use`. |
| 26 | Med | Deleting one mapping cleared marks another mapping still justified. | §10.4; `mapping.json` case. |
| 27 | Med | Entra-only rules had no vendor field. | `config.vendor` (§9.1). |
| 28 | Med | Tenant/domain/org restrictions only checked at link time. | §9.6: checked on every login. |
| 29 | Low | Guests could hold `book.kind`. | §3.2: refused for guests. |
| 30 | Low | Reserved username list deferred to a list that does not exist. | §10.3: this list is authoritative. |
| 31 | Low | `via` identifier unclear. | Group slug (§5.5, access README). |
| 32 | Low | TUI deleting working-tree files could lose edits. | §8.8: TUI stops syncing and reports, never deletes. |
| 33 | Low | R2/R3 missed the `4410` and folders-event signals. | R2 extended. |
| 34 | Low | Retention changed silently on org creation; `access_history` retention undefined. | §3.1 explicit choice; §16.2. |
| 35 | Low | Unauthenticated `/start` writes rows unbounded. | §9.3 per-IP, global and live-state limits. |
| 36 | Low | CRDT §5 said socket cap 10; the server default is 32. | Corrected (pre-existing). |

After the fixes: `cd spec/go && gofmt -l . && go vet ./... && go test -count=1 ./...` green; vectors access 36/15/17, sso 42/28/17/13, device-flow 12/3/12.
