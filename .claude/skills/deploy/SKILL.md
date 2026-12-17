---
name: deploy
description: Deploy lumi to production (push the umbrella main to Gitea), pass the CI gate, watch the Gitea run, check health, and roll back. Covers what deploys, push order, secrets location and the Tailscale exposure gotcha.
argument-hint: "[umbrella sha or tag for a rollback]"
disable-model-invocation: true
---

# Deploy lumi $ARGUMENTS

Source of truth: `deploy/README.md` (pt-BR; secrets, first run, rollback, security). This is the runnable short form.

## What deploys

- Pushing the umbrella `main` to Gitea runs `.gitea/workflows/deploy.yml` on the runner `zima-runner`. It builds, backs up, then runs `docker compose -p lumi-prod up -d` from `deploy/compose.prod.yaml`.
- Only `server` and `web-client` (web + `web-client/admin` panel) deploy. TUI, site and Apple don't (the site deploys to Vercel on its own).
- Docs and `**/*.md` changes don't deploy.
- Each service sits behind a Tailscale sidecar (TS_USERSPACE, Serve on 443): web `https://lumi.taildfba5.ts.net`, API `https://lumi-api.taildfba5.ts.net`, admin panel `https://lumi-admin.taildfba5.ts.net`.
- Gotcha: with TS_USERSPACE the sidecar forwards any tailnet connection to the container's `127.0.0.1`, so binding to loopback does not isolate anything. The owner accepted the tailnet-internal exposure.
- No CI or deploy ever runs on GitHub (it only mirrors code).

## 1. Push, in this order

Hours: push only Mon–Fri 19:00–01:00 or weekends 07:00–01:00 (-0300); the deploy run's time is visible. The git-guard hook refuses otherwise.

1. Each changed submodule (`server`, `web-client`, others too) to **both** remotes. Their Gitea CI starts on the push tip:
   ```sh
   git -C server -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main && git -C server push gitea main
   ```
2. Then the umbrella (with the bumped pointers) to both remotes:
   ```sh
   git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main && git push gitea main
   ```

## 2. The CI gate

`deploy/ci-gate.sh` refuses the deploy unless the Gitea CI of `server` (`lumi/lumi-server`) and `web-client` (`lumi/lumi-web`) is **green on the exact SHA** the umbrella pins. `pending` waits up to 25 min; red is red, no fallback; no status (SHA was not a push tip, API down, no token) falls back to running the suites inside the job. There is no skip. To unblock: fix CI in the submodule, push both remotes, bump the umbrella pointer, push again. Test the gate offline: `sh deploy/test-ci-gate.sh`.

## 3. Watch the run

The Gitea token lives in the tea config (`~/Library/Application Support/tea/config.yml`, login `gitea`); load it into a variable, never print or paste it.
```sh
T=$(awk '/token:/{print $2; exit}' "$HOME/Library/Application Support/tea/config.yml"); SHA=$(git rev-parse --short HEAD)
for i in $(seq 1 80); do r=$(curl -s -m 15 -H "Authorization: token $T" "http://100.66.72.35:3001/api/v1/repos/lumi/lumi/actions/runs?limit=5" | python3 -c "
import json,sys
for x in json.load(sys.stdin)['workflow_runs']:
  if x['head_sha'].startswith('$SHA'): print(x['id'],x['status'],x['conclusion']); break" 2>/dev/null)
 case "$r" in *completed*) echo "deploy: $r"; break;; esac; sleep 30; done
```
Run it with `run_in_background` or a Monitor, not a long foreground sleep. Submodule CI status for a pinned SHA: `GET /api/v1/repos/lumi/<repo>/commits/<sha>/status` with the same token. Web UI: `http://100.66.72.35:3001/lumi/lumi/actions`.

## 4. Health

```sh
curl -fsS https://lumi-api.taildfba5.ts.net/healthz   # {"status":"ok"}
curl -fsS https://lumi-api.taildfba5.ts.net/readyz    # {"status":"ok"} (database ok)
for u in https://lumi.taildfba5.ts.net/ https://lumi-admin.taildfba5.ts.net/; do curl -s -m 15 -o /dev/null -w "$u %{http_code}\n" $u; done
```
A new server route answering 401 rather than 404 proves the new build is live. Never open a browser yourself; the owner checks the UI.

## 5. Rollback

Gitea → Actions → **deploy** → *Run workflow* on `main` with `ref` = an umbrella SHA or tag whose submodules have green CI (it refuses refs outside `main`'s history). Migrations are not reverted automatically; restoring a dump is the owner's call and is described in `deploy/README.md` ("Rollback"). Don't run it without asking.

## Secrets

All secrets and variables are **organization-level** in Gitea (org `lumi` → Settings → Actions): `DEPLOY_SSH_KEY`, `TS_OAUTH_SECRET`, `LUMI_DB_PASSWORD`, `CI_STATUS_TOKEN`, and the variables `LAN_GIT_URL`, `LAN_GIT_SSH_URL`, `GIT_SSH_KNOWN_HOSTS`, `TAILNET_DOMAIN`. Names and how to obtain them: `deploy/README.md`. Never print, echo or inline a value. The admin bootstrap secrets `LUMI_ADMIN_USERNAME`/`PASSWORD` were deleted after the first deploy on purpose (empty = no-op).
