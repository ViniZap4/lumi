#!/bin/sh
# Deploy gate: refuse to deploy unless each deployed submodule's CI is green
# on the exact SHA the umbrella commit pins (see deploy/README.md, "Portão de CI").
#
# Usage: deploy/ci-gate.sh <path>=<gitea-repo> [<path>=<gitea-repo> ...]
#   e.g. deploy/ci-gate.sh server=lumi-server web-client=lumi-web
# Run from the root of an umbrella checkout (the pinned SHAs come from the
# gitlinks in HEAD, so the submodules need not be checked out for the status
# lookup; they must be for the fallback).
#
# For each submodule it asks Gitea for the combined commit status of the
# pinned SHA (GET /api/v1/repos/<org>/<repo>/commits/<sha>/status):
#   success                       -> green, next submodule
#   failure | error | warning     -> red: refuse the deploy (no fallback; red is red)
#   pending                       -> poll until GATE_WAIT_SECONDS (one deadline shared
#                                    by all submodules), then refuse
#   no statuses / only 'skipped' / API unavailable -> fallback: run the submodule's test suite
#                                    here (GATE_FALLBACK=1, the default), else refuse
#
# Environment:
#   GITEA_URL          base URL of Gitea reachable from the job (required)
#   CI_STATUS_TOKEN    Gitea token with read access to the submodule repos
#                      (without it every lookup is "unavailable" -> fallback)
#   GATE_ORG           Gitea organisation (default: lumi)
#   GATE_WAIT_SECONDS  total time to wait on pending CI, across all submodules
#                      (default: 1500; keep it well under the job's timeout-minutes)
#   GATE_POLL_SECONDS  poll interval (default: 20)
#   GATE_FALLBACK      1 = run the test suite when there is no status (default), 0 = refuse
#   GATE_FALLBACK_CMD  override of the fallback runner (tests); called as
#                      "$GATE_FALLBACK_CMD <path> <sha>"
#
# Exit status: 0 when every submodule is green, 1 otherwise.
set -eu

: "${GITEA_URL:?GITEA_URL não definido}"
GATE_ORG=${GATE_ORG:-lumi}
GATE_WAIT_SECONDS=${GATE_WAIT_SECONDS:-1500}
GATE_POLL_SECONDS=${GATE_POLL_SECONDS:-20}
GATE_FALLBACK=${GATE_FALLBACK:-1}
CI_STATUS_TOKEN=${CI_STATUS_TOKEN:-}
# One deadline for the whole gate, so N pending submodules cannot add up to
# N x GATE_WAIT_SECONDS and push the deploy past the job timeout mid-rollout.
GATE_DEADLINE=$(( $(date +%s) + GATE_WAIT_SECONDS ))

err() { echo "::error::$*"; }
note() { echo "ci-gate: $*" >&2; }

# fetch_status <repo> <sha>: prints the response body; returns 0 on HTTP 200,
# 1 when the API is unavailable (no token, network error, non-200).
fetch_status() {
  [ -n "$CI_STATUS_TOKEN" ] || { note "CI_STATUS_TOKEN ausente: sem consulta ao Gitea"; return 1; }
  command -v curl >/dev/null 2>&1 || { note "curl ausente no job"; return 1; }
  body_file=$(mktemp)
  code=$(curl -sS -o "$body_file" -w '%{http_code}' --max-time 20 \
    -H "Authorization: token $CI_STATUS_TOKEN" -H 'Accept: application/json' \
    "$GITEA_URL/api/v1/repos/$GATE_ORG/$1/commits/$2/status" 2>/dev/null) || code=000
  if [ "$code" != 200 ]; then
    note "API de status do Gitea respondeu HTTP $code para $GATE_ORG/$1@$2"
    rm -f "$body_file"
    return 1
  fi
  cat "$body_file"
  rm -f "$body_file"
}

# json_state / json_total / json_contexts: minimal extraction from Gitea's
# compact CombinedStatus JSON. The top-level "state" is the only "state" key
# (each entry in "statuses" carries its state under "status").
json_state() { tr -d '\n' | sed -n 's/.*"state"[[:space:]]*:[[:space:]]*"\([a-z]*\)".*/\1/p'; }
json_total() { tr -d '\n' | sed -n 's/.*"total_count"[[:space:]]*:[[:space:]]*\([0-9]*\).*/\1/p'; }
json_contexts() {
  tr -d '\n' | grep -o '"status"[[:space:]]*:[[:space:]]*"[a-z]*"[^}]*"context"[[:space:]]*:[[:space:]]*"[^"]*"' \
    | sed 's/"status"[[:space:]]*:[[:space:]]*"\([a-z]*\)".*"context"[[:space:]]*:[[:space:]]*"\([^"]*\)"/\2: \1/' \
    | paste -sd ';' - | sed 's/;/; /g'
}

# check_one <path> <repo> <sha>: sets VERDICT to green|red|unknown.
check_one() {
  while :; do
    if ! body=$(fetch_status "$2" "$3"); then
      VERDICT=unknown; return
    fi
    state=$(printf '%s' "$body" | json_state)
    total=$(printf '%s' "$body" | json_total)
    if [ "${total:-0}" = 0 ]; then
      note "$1: nenhum status de CI registrado em $GATE_ORG/$2@$3"
      VERDICT=unknown; return
    fi
    case "$state" in
      success) VERDICT=green; return ;;
      skipped)
        # Gitea >= 1.24 marks jobs skipped by path/conditional filters: nothing ran,
        # so treat it like no status (run the suite) rather than as red.
        note "$1: CI pulado (skipped) em $GATE_ORG/$2@$3"
        VERDICT=unknown; return ;;
      pending)
        if [ "$(date +%s)" -ge "$GATE_DEADLINE" ]; then
          err "CI de $1 ($GATE_ORG/$2) ainda pendente em $3 ao fim da espera total de ${GATE_WAIT_SECONDS}s: deploy recusado. Espere o CI terminar e rode o deploy de novo."
          VERDICT=red; return
        fi
        note "$1: CI pendente em $3 ($(printf '%s' "$body" | json_contexts)); aguardando ${GATE_POLL_SECONDS}s"
        sleep "$GATE_POLL_SECONDS"
        ;;
      *)
        err "CI de $1 ($GATE_ORG/$2) NÃO está verde no SHA fixado $3: estado '${state:-desconhecido}' ($(printf '%s' "$body" | json_contexts)). Deploy recusado: corrija o CI do submódulo e atualize o ponteiro no guarda-chuva, ou faça rollback para um ref com CI verde."
        VERDICT=red; return
        ;;
    esac
  done
}

# Default fallback: run the submodule's suite in the job's Docker, through the
# same Dockerfile build stage the deploy builds next (its layers are reused).
fallback_default() {
  tag="lumi-ci-gate-$1:$(printf '%s' "$2" | cut -c1-12)"
  rc=0
  case "$1" in
    server)
      docker build -q --target builder -t "$tag" server >/dev/null &&
        docker run --rm --network none "$tag" sh -ec '
          unformatted=$(find . -name "*.go" -not -path "./third_party/*" | xargs gofmt -l)
          [ -z "$unformatted" ] || { echo "sem gofmt: $unformatted"; exit 1; }
          go vet ./...
          go test -race -count=1 ./...' || rc=1
      ;;
    web-client)
      docker build -q --target builder -t "$tag" web-client >/dev/null &&
        docker run --rm --network none "$tag" sh -ec '
          npx --no-install svelte-check --tsconfig ./tsconfig.json --threshold error
          npm test' || rc=1
      atag="lumi-ci-gate-admin:$(printf '%s' "$2" | cut -c1-12)"
      { docker build -q --target build --build-arg LUMI_ADMIN_ORIGIN=https://lumi-admin.example.ts.net \
          -t "$atag" web-client/admin >/dev/null &&
        docker run --rm --network none "$atag" sh -ec 'npm run check -- --threshold error && npm test'; } || rc=1
      docker image rm -f "$atag" >/dev/null 2>&1 || true
      ;;
    *)
      err "sem suíte de fallback conhecida para o submódulo $1"
      rc=1
      ;;
  esac
  docker image rm -f "$tag" >/dev/null 2>&1 || true
  return "$rc"
}

[ "$#" -gt 0 ] || { err "uso: deploy/ci-gate.sh <path>=<repo> ..."; exit 1; }

failed=""
for pair in "$@"; do
  path=${pair%%=*}
  repo=${pair#*=}
  sha=$(git ls-tree HEAD -- "$path" | awk '$2 == "commit" { print $3 }')
  if ! printf '%s' "$sha" | grep -Eq '^[0-9a-f]{40}$'; then
    err "não achei o ponteiro do submódulo $path no commit do guarda-chuva"
    failed="$failed $path"
    continue
  fi
  VERDICT=unknown
  check_one "$path" "$repo" "$sha"
  case "$VERDICT" in
    green)
      note "$path @ $sha: CI verde" ;;
    unknown)
      if [ "$GATE_FALLBACK" != 1 ]; then
        err "sem status de CI para $path ($GATE_ORG/$repo) em $sha e fallback desligado: deploy recusado."
        failed="$failed $path"
      else
        note "$path @ $sha: sem status utilizável; rodando a suíte de testes do submódulo aqui (fallback)"
        if ${GATE_FALLBACK_CMD:-fallback_default} "$path" "$sha"; then
          note "$path @ $sha: suíte de testes passou (fallback)"
        else
          err "suíte de testes de $path FALHOU no SHA fixado $sha (fallback do portão de CI): deploy recusado."
          failed="$failed $path"
        fi
      fi
      ;;
    *)
      failed="$failed $path" ;;
  esac
done

if [ -n "$failed" ]; then
  err "portão de CI: deploy recusado; submódulos sem CI verde:$failed (ver deploy/README.md, \"Portão de CI\")"
  exit 1
fi
note "todos os submódulos com CI verde nos SHAs fixados"
