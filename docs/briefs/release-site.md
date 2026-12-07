# Brief: Release, install and site

Epic LUMI-146 (LUMI-147 installer, 148 native packages, 149 release, 150 Docker images, 151 downloads page, 152 landing, 153 READMEs). Theme work LUMI-194/195/196 belongs to the site-themes brief: reference it, do not duplicate; only avoid touching `site/src/lib/themes.ts` and theme CSS here.

## 1. Goal and the owner's words

> "colocar as versões mais recentes… colocar a build mais recente, mudar o sistema de download, quero que para o TUI/CLI a pessoa dá um copy/paste com um comando e isso já instala, como é feito em vários CLIs/TUIs, e funcione em diversos sistemas (archlinux, debian, opensuse, macos, windows), também subir a versão web/server, talvez configurar e subir um container docker… para que a pessoa possa facilmente configurar e isso aparecer em downloads talvez redirecionando na doc de instalação do servidor, atualizar a landing e corrigir seus problemas, atualizar o readme dos repos"

Outcome: a new release (v0.3.0) with current builds, a one-line installer per OS, public Docker images plus a self-host compose, a downloads page that leads with the install command, a corrected landing, and current READMEs.

## 2. Current state

- **Release (umbrella `ViniZap4/lumi`)**: latest `v0.2.0` (2026-12-04), assets `Lumi_v0.2.0_macos_universal.dmg`, `lumi-tui_v0.2.0_{darwin,linux}_{amd64,arm64}.tar.gz`, `lumi-tui_v0.2.0_windows_amd64.zip`, `SHA256SUMS.txt`. Built by hand (CLAUDE.md "Releases"); no script, no CI. Asset names embed the version, so `releases/latest/download/<name>` cannot work: an installer must resolve the tag first.
- **tui-client**: version via `-ldflags -X main.Version=` (`main.go:25`, `lumi version` prints it, `main.go:273`); `build.sh` is just `go build`. CI only in `.gitea/workflows/ci.yml` (gofmt, vet, test). No release workflow, no goreleaser, no install script. Binary name `lumi` (`lumi.exe`). Unknown: archive internal layout; the agent must inspect a v0.2.0 tarball and keep it stable (binary at the archive root).
- **server**: `server/Dockerfile` is a multi-stage cgo build (rust yrs -> go -> distroless/cc, nonroot 65532, `/vaults`), amd64/arm64 capable but only built on the owner's server. Healthcheck `/lumi-server version`. No GHCR publishing. `server/README.md` is 58 lines and points at `docker compose up -d postgres` for dev only.
- **web-client**: `Dockerfile` (node build -> nginx 1.30, port 80) bakes `VITE_LUMI_SERVER_URL` at build (`web-client/src/lib/api.ts:55`, `src/main.ts:24` falls back to `location.origin` when unset, via `publicServer`). A public image must not bake a URL: build with the arg empty so it falls back to same origin, and put nginx in front of the API (see Wave 2). CSP is duplicated in `index.html` and `nginx.conf` and must stay identical. `web-client/admin/Dockerfile` exists (SvelteKit BFF).
- **Compose**: `docker-compose.yml` (dev, builds from source, needs submodules) and `.env.example` (defaults `POSTGRES_PASSWORD=lumi`, `LUMI_REQUIRE_TLS=false`: fine for dev, unsafe as a self-host sample). `deploy/compose.prod.yaml` is the owner's Tailscale prod stack, not a template for others.
- **Site (`site/`, Vercel, `lumi-note.vercel.app`)**: `src/lib/release.ts` hand-edited tag/date/assets (v0.2.0); the landing section `#baixar` (`src/landing/Landing.svelte:215`) and the docs page `docs/pages/<locale>/instalar.svelte` render it; server docs `servidor` and `producao`. `public/` has only favicon, og.png, robots. No `install.sh`/`install.ps1` hosted. Every new string goes into all three catalogs (`pt-BR.ts`, `en.ts`, `es.ts`), `npm run check` enforces it.
- **READMEs**: umbrella `README.md` Download table is hand-written for v0.2.0; `server` 58 lines, `web-client` 84, `tui-client` 365, `apple-client` 92, `site` 32. Check each for stale versions, missing install and Docker instructions.
- **CI**: Gitea Actions only (`.gitea/workflows/{ci,deploy}.yml`, runner `zima-runner`); no `.github/` anywhere. GHCR publishing needs GitHub Actions (or a manual `docker buildx` push with a PAT). The Gitea runner cannot push to GHCR without a PAT secret.

### Landing problems found (confirm each with a screenshot or grep, then fix in LUMI-152)

1. Version and date are hardcoded in `release.ts` and in the README table: they drift every release. Generate both from one source (see Wave 3).
2. The download section lists only archives; no copy-paste command, no Docker, no server path, no per-OS grouping (Terminal rows are six flat assets).
3. `instalar` says "put `lumi` on your PATH" with no how-to per OS; the Web section tells people to find the Compose themselves ("There is no public lumi instance") and never links a ready compose.
4. Landing claims to re-verify against the shipped features: demos and copy mention features by wave; the agent must diff the feature list against `docs/BACKLOG.md` "Entregue" and fix stale or missing items (Projects v2, Slides/Sheets if shipped, dates, templates, AI, mirrors/publish).
5. `vercel.json` is the only host config: no redirect for `/install.sh` or `/install.ps1`; add rewrites (or static files in `public/`).
6. Light themes are poor (LUMI-195): out of scope here, covered by the themes brief.
7. Spanish catalog lags English for new strings: check parity of meaning, not just keys.
8. No `<noscript>`/no-JS download links: the whole page is an SPA with prerendered HTML per route (`build/pages.ts`); verify the prerender includes the download commands so they are in the HTML for crawlers and no-JS users.

## 3. Scope: waves

### Wave 0: spec (S, no Opus needed except where noted)
New doc `docs/SPEC-RELEASE.md` (normative, short): asset naming (versioned and unversioned alias), `SHA256SUMS.txt` format (`<sha256>  <file>`), install script contract (OS/arch matrix, install dir, env overrides `LUMI_VERSION`, `LUMI_INSTALL_DIR`, `LUMI_NO_MODIFY_PATH`, exit codes, never sudo, never run unverified), image names and tags (`ghcr.io/vinizap4/lumi-server`, `lumi-web`, `lumi-admin`: `X.Y.Z`, `X.Y`, `latest`, platforms `linux/amd64,linux/arm64`), version source of truth, release checklist and commit-hours rule. Amend `CLAUDE.md` "Deploy, remotes and releases" and README links afterwards (the manager owns CLAUDE.md edits; the agent proposes the text). Opus review: yes for the install script security contract (supply chain: HTTPS only, checksum from the same release, no `eval`, no `sudo`), no for the rest.

### Wave 1: release automation + installers (L) — LUMI-149, LUMI-147
Repos: umbrella (`scripts/release/`, `.github/workflows/release.yml` optional), `tui-client`, `site/public`.
- `scripts/release/build.sh <tag>`: builds TUI binaries (`CGO_ENABLED=0`, `-X main.Version=<tag>`, `-trimpath -s -w`) for darwin arm64/amd64, linux amd64/arm64, windows amd64 (add windows arm64 and linux riscv64 only if free), archives, checksums, and the DMG step as a documented separate Mac-only stage (Apple client builds only on the owner's Mac, per CLAUDE.md; produce DMG with the existing xcodebuild recipe, then delete DerivedData). Output: `dist/` with versioned names plus unversioned aliases `lumi-tui_darwin_arm64.tar.gz` etc. so `releases/latest/download/<alias>` works. Always writes `SHA256SUMS.txt` covering all files.
- `scripts/release/publish.sh <tag>`: `gh release create` on GitHub and `tea releases create --login gitea --repo lumi/lumi` with identical assets; refuses to run inside commit hours (Mon-Fri 08-19, 01-07) unless `--force` by the owner.
- `install.sh` (POSIX sh, shellcheck clean, also tested with dash/busybox): detect `uname -s/-m` (Linux, Darwin, FreeBSD optional; x86_64/amd64, aarch64/arm64, reject others with a clear message incl. musl note: binary is static so Alpine works); resolve latest tag through `https://api.github.com/repos/ViniZap4/lumi/releases/latest` or the `releases/latest` redirect (no jq dependency; use sed); download with curl or wget; verify SHA256 with `sha256sum`, `shasum -a 256` or `openssl dgst`; extract to `${LUMI_INSTALL_DIR:-$HOME/.local/bin}`; PATH hint for sh/bash/zsh/fish; print `lumi version`; `--version vX.Y.Z`, `--uninstall`, `--dry-run`. Distros to test in containers (colima): debian, ubuntu, archlinux, opensuse/tumbleweed, fedora, alpine; macOS tested by the owner only (script logic is the same). Note macOS Gatekeeper: curl-downloaded binaries carry no quarantine attribute, so no xattr step for the TUI.
- `install.ps1` (PowerShell 5.1 and 7): detect arch, download zip, verify `Get-FileHash`, install to `%LOCALAPPDATA%\Programs\lumi`, add to user PATH (`[Environment]::SetEnvironmentVariable(...,'User')`), no admin, `-Version`, `-Uninstall`. Pester-free smoke test via `pwsh` in a container if available, else owner verifies.
- Hosting: files live in `site/public/install.sh` and `install.ps1` (served at `https://lumi-note.vercel.app/install.sh`, `Content-Type: text/plain`) as the canonical, versioned-with-site URL; the umbrella keeps the source of truth in `scripts/install/` and `site/` copies it (a drift test or sync script, like `scripts/sync-spec.sh`). Command shown to users: `curl -fsSL https://lumi-note.vercel.app/install.sh | sh` and `irm https://lumi-note.vercel.app/install.ps1 | iex`.
- Tests: `scripts/install/test/` with a local fake release server (python3 http.server serving a fixture tarball + SHA256SUMS), cases: ok, checksum mismatch aborts, unsupported arch, no curl/wget, existing install upgrade, PATH hint, `--dry-run` writes nothing.
- Cut `v0.3.0`: freeze point decided by the manager (after other waves of tonight merge), then run build + publish on the owner's Mac. Never during commit hours; the agent prepares, the manager or owner fires the tag.
Acceptance: fresh debian/arch/opensuse/fedora/alpine container runs the one-liner and `lumi version` prints the tag; tampered archive makes the script exit non-zero without installing; both remotes show identical assets; README/site no longer need hand-editing of file names.

### Wave 2: Docker images + self-host compose (M-L) — LUMI-150
Repos: `server`, `web-client`, umbrella `deploy/selfhost/`, workflows.
- Make the web image environment-agnostic: no baked server URL (empty arg => same origin), runtime override through an entrypoint that renders `/config.json` or env-substituted nginx template (`LUMI_API_UPSTREAM`) so nginx reverse-proxies `/api` and `/ws` to the server on the same origin (this also removes the CORS/`LUMI_ALLOWED_ORIGINS` setup friction). CSP: keep `index.html` and `nginx.conf` identical; WS goes same-origin so `'self'` works. Check the SW never caches `/api/`.
- Publish workflow: `.github/workflows/docker.yml` in `lumi-server` and `lumi-web` (and `web-client/admin`), trigger on tag `v*`, `docker/setup-qemu` + `buildx`, `linux/amd64,linux/arm64`, push to GHCR with `GITHUB_TOKEN` (`packages: write`), OCI labels (`org.opencontainers.image.source`, `version`, `licenses=AGPL-3.0`), `provenance: true`, optional cosign keyless sign. Server image needs submodule `third_party/y-crdt` (`submodules: recursive`); arm64 cgo-Rust build under QEMU is slow (can exceed 60 min): prefer native `ubuntu-24.04-arm` runners with a manifest merge step. Packages must be set to public once (owner clicks in GitHub; document it). Gitea runner stays for prod deploy only; do not move prod to GHCR in this wave.
- `deploy/selfhost/compose.yaml` (+ `.env.example`, `README.md` in pt-BR as ops docs): postgres (pinned), server, web (+ optional admin behind a profile), healthchecks, restart policies, a named volume for vaults, `LUMI_REQUIRE_TLS` default sensible when behind a proxy, no default password: an `init.sh` or compose `${POSTGRES_PASSWORD:?}` forces the user to set one, first-boot admin via `LUMI_ADMIN_USERNAME/PASSWORD` with a note to delete after. Optional Caddy profile for automatic HTTPS with `LUMI_DOMAIN`. Provide one-liner: `curl -fsSL https://lumi-note.vercel.app/selfhost/compose.yaml -o compose.yaml` + generated `.env` script (`openssl rand`), then `docker compose up -d`.
- Smoke test (CI or local colima): compose up from the published-style images built locally, `/readyz` 200, login with bootstrap admin, web loads, WS upgrade works through the nginx proxy.
Acceptance: `docker compose up -d` on a clean amd64 and arm64 host gives a working server+web in under 2 minutes; images are public and multi-arch (`docker buildx imagetools inspect`); image sizes recorded; non-root; no secrets in layers.

### Wave 3: site, downloads, docs, READMEs (M) — LUMI-151, 152, 153
Repos: `site`, umbrella README, every repo README. Depends on Wave 1 (URLs, asset names) and Wave 2 (image names, compose URL); can start with placeholders behind `release.ts`.
- Single source of release data: a generated `site/src/lib/release.generated.ts` (or JSON) produced by `scripts/release/` and consumed by `release.ts`, the README generator and the docs; a check (`npm run check`) fails if tag in site differs from the newest git tag.
- Downloads: a dedicated route `/baixar` (`/en/download`, `/es/descargas`; keep `#baixar` anchor working) with tabs per OS (macOS, Linux, Windows) defaulting to the visitor's OS (`navigator.userAgentData`/UA hint; no tracking), each with a copy button (keyboard reachable, `aria-live` "copiado"), then: macOS app DMG (+ Gatekeeper note), TUI native packages when they exist, Docker/self-host card linking `docs/servidor` with the compose snippet, web note, checksums + verify instructions, "all releases" link. Reduce Motion respected on the copy feedback.
- Docs: rewrite `instalar` (per-OS one-liners, uninstall, upgrade, verify checksum) and `servidor`/`producao` (Docker quickstart first, then manual/Postgres, then the Tailscale prod as an example) in all three languages; new redirects in `vercel.json` (`/install.sh`, `/install.ps1`, `/selfhost/*`); update `registry.ts` specs list; JSON-LD `SoftwareApplication` version from the release data.
- Landing: fix the audit list in section 2; refresh feature copy and counts against `docs/BACKLOG.md`; screenshots/demos only where already exist; keep perf (LCP, no new heavy deps).
- READMEs (all repos, English; ops docs pt-BR if existing ones are): umbrella (one-liner install, Docker quickstart, links to docs), `server` (image, env table pointer, migrations, build), `web-client` (image, env, dev), `tui-client` (install one-liner, uninstall, version), `apple-client` (DMG, Gatekeeper, build), `site` (release data flow), `spec` if stale. Badges only if they are real (release, license).
Acceptance: `cd site && npm run check && npm run build` green; every new string in three catalogs; Lighthouse a11y >= 95 on `/baixar`; copy buttons work with keyboard only; no hardcoded version outside the generated file (grep test).

### Wave 4: native packages (M-L) — LUMI-148, after Wave 1 ships and the owner provides accounts
- nfpm config producing `.deb` and `.rpm` (amd64, arm64) attached to the release; `install.sh` stays the default and the packages are listed on the downloads page.
- Homebrew tap repo `ViniZap4/homebrew-lumi` (formula for the TUI; cask for the DMG, which is unnotarized so the cask needs a caveat), AUR `lumi-bin` PKGBUILD (agent writes it, the owner pushes with their AUR key), Scoop bucket JSON, winget manifest (PR to `microsoft/winget-pkgs`). Auto-bump from the release script (checksums from `SHA256SUMS.txt`).
- Optional: `lumi self-update` in the TUI that reuses the install.sh logic (verify first, spec in SPEC-RELEASE).
Dependencies: owner decision on accounts (below). Sizes below.

## 4. Decisions (recommended default adopted unless the owner objects)

1. **Hosting of install scripts**: `lumi-note.vercel.app/install.sh` (site `public/`), with the raw GitHub URL as a documented fallback. Default adopted.
2. **Registry**: GHCR public, org user `ghcr.io/vinizap4/*`, multi-arch, built by GitHub Actions on tag; Docker Hub later if asked. Default adopted.
3. **Release tool**: plain shell scripts in `scripts/release/` (not goreleaser): the DMG is a Mac-only stage and goreleaser adds a dependency for little. goreleaser/nfpm only for Wave 4 packaging. Default adopted.
4. **Version**: next release is `v0.3.0` (features since 0.2.0 are substantial; no 1.0 claim yet). Default adopted.
5. **Signing**: SHA256SUMS plus GitHub build provenance for images (`provenance: true`); cosign keyless optional and off by default; the DMG stays ad-hoc signed and not notarized (needs a paid Apple Developer account). Default adopted.
6. **Windows arm64 and FreeBSD**: skip for v0.3.0. Default adopted.
7. **Owner (hard to reverse): public package namespaces and accounts.** Creating Homebrew tap `homebrew-lumi`, AUR package name `lumi-bin` (name collision check needed), winget publisher id, Scoop bucket, and making the GHCR packages public publishes the project name externally. Needs the owner's go-ahead and credentials. Wave 4 is blocked on it; Waves 0-3 are not.
8. **Owner (hard to reverse): moving prod to GHCR images.** Not recommended now; prod keeps building on the server (`deploy/compose.prod.yaml`) until the images prove stable for two releases.
9. **Owner (hard to reverse): domain.** The install URL is printed in docs, READMEs and every user's shell history. Today it is `lumi-note.vercel.app`; a custom domain later would need the old URL to keep redirecting forever. Recommend shipping on Vercel now and keeping `/install.sh` stable as a permanent redirect target.

## 5. Risks and gotchas

- Commit hours: no git/CI/release time Mon-Fri 08-19 or 01-07. Always commit with `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh -m "..."`. Tagging and `gh/tea release create` count: the agent prepares, the manager fires outside the window.
- Never add Co-Authored-By or any Claude attribution. Submodules: push to origin (GitHub) and gitea; umbrella: origin only. After submodule work the manager bumps pointers.
- Never launch GUI apps (no `open`, osascript). DMG build uses the xcodebuild recipe in CLAUDE.md; delete DerivedData, `.build`, generated xcodeproj after. Disk is low: use colima for distro tests, then `docker system prune -af --volumes`, `colima delete -f`, remove `~/.colima/_lima/_disks ~/Library/Caches/{colima,lima}`; use a temp `DOCKER_CONFIG` with `{}` and `DOCKER_HOST=unix://$HOME/.colima/default/docker.sock`. Never install toolchains on the Mac.
- Server image: cgo + libyrs patched build (`scripts/yrs-patched-src.sh`, `strip-lto.sh`, `GOTOOLCHAIN=go1.26.11`); QEMU arm64 Rust builds are very slow, use native arm runners. Submodule `server/third_party/y-crdt` must be checked out in the workflow.
- Piping `curl | sh`: the script must be wrapped in a `main` function so a truncated download cannot run partially; fail closed on checksum errors; never `sudo`.
- Web CSP in `index.html` and `nginx.conf` must stay identical; bundle budget `shell.js` <= 180.4 KB: this brief should not touch the app bundle except the runtime-config shim (keep it tiny, outside the shell chunk).
- Env-agnostic web image changes how `LUMI_ALLOWED_ORIGINS` is used: same-origin proxy means the default origin is the public URL; document it.
- `.env.example` defaults (`lumi`/`lumi`) must never be copied into the self-host sample.
- Site: three catalogs per string; `build/pages.ts` prerender must include the new route; `vercel.json` rewrite order (static files first).
- GitHub Actions vs Gitea runner: new workflows go to GitHub (`.github/workflows/`) only for public artifacts (images); existing Gitea CI/deploy is untouched. Gitea has no GHCR access, so mirror workflows must not run twice.
- Not an Apple/web/TUI behaviour change: no KeyRouter, keymap or perf-budget impact. The downloads page still follows keyboard-first (tabs by arrow keys, copy by Enter, `c` hint optional).

## 6. Agent prompts

### Agent A: spec (Opus review after)
You are the spec agent for lumi (monorepo at /Users/vinizap/Projects/personal/lumi; read CLAUDE.md "Deploy, remotes and releases", deploy/README.md, docs/briefs/release-site.md). Write `docs/SPEC-RELEASE.md` (English, house style of docs/): asset naming with versioned names and unversioned aliases, SHA256SUMS format, install.sh/install.ps1 contract (OS/arch matrix, install dirs, env overrides, exit codes, security rules: HTTPS only, checksum verified before extraction, no sudo, no eval, main-function wrapper), image names/tags/platforms, version source of truth, release checklist including the commit-hours rule and both remotes, and the generated release-data contract the site consumes. Do not write code. Propose (do not apply) the CLAUDE.md edit text in your report. Commit with `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh -m "docs(monorepo): spec: release and install contract"`, `git pull --rebase`, push to origin only. Never add Co-Authored-By. Report in under 120 words: file, open questions, commit hash.

### Agent B: release scripts and installers (after A)
Implement Wave 1 per docs/briefs/release-site.md and docs/SPEC-RELEASE.md. Files: `scripts/release/{build,publish}.sh`, `scripts/install/{install.sh,install.ps1,test/}` in the umbrella; copy to `site/public/` via a sync script with a drift check. POSIX sh only, shellcheck clean, main-function wrapper, checksum verification, `--dry-run`, `--version`, `--uninstall`. Test with a local fake release server and containers for debian, ubuntu, archlinux, opensuse/tumbleweed, fedora, alpine using colima (temp DOCKER_CONFIG, see CLAUDE.md "Local tooling"); clean up all containers and caches afterwards. Do not tag or publish a release, do not run GUI apps, do not install toolchains on the Mac. Commit with the safe-commit script, conventional messages (`feat(monorepo, release): ...`, `feat(site, install): ...`), no Co-Authored-By, submodules to origin and gitea, umbrella origin only. Report: files, test matrix results, what the manager must run to cut v0.3.0 (exact commands).

### Agent C: Docker images and self-host compose (after A)
Implement Wave 2. Make the web image environment-agnostic with a same-origin nginx proxy to the server (keep CSP identical in index.html and nginx.conf), add GitHub Actions publish workflows for server, web and admin images (multi-arch, GHCR, native arm runners, OCI labels, provenance), and `deploy/selfhost/{compose.yaml,.env.example,README.md,init.sh}` (README in pt-BR). No default passwords. Verify locally with colima (build, compose up, `/readyz`, bootstrap admin login, WS through the proxy), then clean up (DerivedData-style cleanup rules in CLAUDE.md). Do not touch deploy/compose.prod.yaml or the Gitea deploy workflow. Commit with safe-commit.sh, scopes `server, docker`, `web, docker`, `monorepo, deploy`; submodules to origin+gitea; no Co-Authored-By. Report: image sizes, test results, the one-time manual steps for the owner (make GHCR packages public).

### Agent D: site, downloads, docs, READMEs (after B/C URLs are fixed; can start with placeholders)
Implement Wave 3 in `site/` and all repo READMEs per docs/briefs/release-site.md. Add the generated release data, the `/baixar` page in three languages (OS tabs, copy buttons, Docker card, checksums), rewrite `instalar`/`servidor`/`producao`, fix the landing audit list (verify each item first and report which were real), update `vercel.json`, and refresh every README. Every string in pt-BR, en, es catalogs. Do not touch theme files (LUMI-194..196 are another brief). Verify `npm run check`, `npm run build`, and an offscreen headless Playwright render with a mock (never launch GUI apps). Commit with safe-commit.sh, scopes `site, download`, `site, docs`, `docs(<repo>, readme)`; push submodules to origin and gitea; no Co-Authored-By. Report: pages, strings added, audit findings confirmed, build output.

### Agent E: native packages (later, blocked on owner decision 7)
Implement Wave 4: nfpm config for .deb/.rpm, Homebrew formula and cask, AUR PKGBUILD, Scoop and winget manifests, auto-bump from SHA256SUMS. Write files only; do not push to external registries or open PRs without the manager's go. Same commit rules and report format.

## 7. Sizes

| Wave | Size | Notes |
|---|---|---|
| 0 spec | S | one doc, Opus review of the security contract |
| 1 release scripts + installers | L | cross-distro test matrix, PowerShell |
| 2 Docker + self-host | M-L | arm64 cgo build, web runtime config |
| 3 site, downloads, READMEs | M | three languages, six READMEs |
| 4 native packages | M-L | blocked on owner accounts |

Order: 0 -> (1 and 2 in parallel) -> 3 (can start early on placeholders) -> cut v0.3.0 at the manager's freeze, outside commit hours -> 4.
