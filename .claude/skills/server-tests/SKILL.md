---
name: server-tests
description: Run the lumi-server Go tests (cgo yrs) against a throwaway Postgres in colima - toolchain, LUMI_TEST_DATABASE_URL, the known allowed crdt failures, -race, the migration checks and the cleanup. Use whenever server tests need a database.
argument-hint: "[package pattern, default ./...] [db name, default lumi_test]"
---

# Server tests with Postgres in colima

Arguments: $ARGUMENTS (package pattern, then an optional database name; one database per agent, e.g. `lumi_l1`, `lumi_e5`).

## 1. libyrs and the toolchain

- Use `GOTOOLCHAIN=go1.26.12` (go.mod's toolchain, same as CI).
- `server/internal/crdt/{lib,include}` must exist (gitignored; `make libyrs`). Since Go 1.26.x an unstripped `libyrs.a` fails with `disallowed LTO section __LLVM,__bitcode`; `make libyrs` runs `scripts/strip-lto.sh`. Without cargo locally, strip it with llvm-objcopy in a `rust:1.100.0-bookworm` container. A worktree needs `internal/crdt/lib` and `include` copied from the main checkout.
- A darwin `libyrs.a` built before the `server/patches/yrs/*.patch` patches fails `internal/crdt/pending_test.go`.

## 2. Postgres in colima

Each Bash call is a new shell: repeat the two exports in every call that runs `docker`. `S` is the session scratchpad.
```sh
export DOCKER_CONFIG=$S/dockercfg; mkdir -p $DOCKER_CONFIG && echo '{}' > $DOCKER_CONFIG/config.json   # ~/.docker/config.json has a stale credsStore
export DOCKER_HOST=unix://$HOME/.colima/default/docker.sock
colima status >/dev/null 2>&1 || colima start --cpu 4 --memory 6 --disk 20
docker ps --format '{{.Names}}' | grep -qx lumi-ent-pg || docker run -d --name lumi-ent-pg -e POSTGRES_PASSWORD=pw -p 55432:5432 postgres:16.16-alpine3.24
until docker exec lumi-ent-pg pg_isready -U postgres >/dev/null 2>&1; do sleep 1; done
docker exec lumi-ent-pg createdb -U postgres lumi_test   # your own db name if several agents share the container
```
When several agents run in parallel, they share the one container and each creates its own database; never drop another agent's database.

## 3. Run

```sh
cd /Users/vinizap/Projects/personal/lumi/server
LUMI_TEST_DATABASE_URL='postgres://postgres:pw@localhost:55432/lumi_test?sslmode=disable' \
LUMI_SPEC_DIR=/Users/vinizap/Projects/personal/lumi/spec \
GOTOOLCHAIN=go1.26.12 go test -count=1 -p 1 ./...
```
- **Allowed failures (known, only these 4, all in `internal/crdt`):** `TestYjsReplay_*` and `TestApplyUpdateChanged_PendingDeleteGrows`. Anything else failing is yours.
- CI runs `-race`: run `go test -race -count=1` on every package you touched.
- Also run what CI runs: `gofmt -l .` (must print nothing) and `go vet ./...`.
- Tests without `LUMI_TEST_DATABASE_URL` skip the Postgres-backed cases (`*_pg_test.go`); a green run without it proves nothing about them.
- `make test-integration` (testcontainers, the two-server federation suite) needs its own Docker access; run it only when federation changed.

## 4. Migrations (when `server/migrations/` changed)

- `bash scripts/check-migrations.sh origin/main`: numbering by merge order, no gaps, shipped migrations immutable.
- Round trip on a scratch database: up, down 1, up again. `migrate` needs `LUMI_DATABASE_URL` and `LUMI_ROOT`:
  ```sh
  docker exec lumi-ent-pg createdb -U postgres lumi_mig
  export LUMI_DATABASE_URL='postgres://postgres:pw@localhost:55432/lumi_mig?sslmode=disable' LUMI_ROOT=$S/vaults
  GOTOOLCHAIN=go1.26.12 go run ./cmd/lumi-server migrate up && GOTOOLCHAIN=go1.26.12 go run ./cmd/lumi-server migrate down 1 && GOTOOLCHAIN=go1.26.12 go run ./cmd/lumi-server migrate up
  ```

## 5. Clean up (disk is low)

- Your database: `docker exec lumi-ent-pg dropdb -U postgres lumi_test`.
- The last agent out (or the coordinator): `docker rm -f lumi-ent-pg`, `docker system prune -af --volumes`, `colima delete -f`, `rm -rf ~/.colima/_lima/_disks ~/Library/Caches/{colima,lima}`.
- Go build cache, only lumi's stale entries: `find ~/Library/Caches/go-build -type f -mmin +120 -delete`.
