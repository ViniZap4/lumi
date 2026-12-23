#!/bin/sh
# Before the switch: the new image reads every stored note (read only, counts
# only) and says what it would refuse. Runs in the deploy job, after the backup
# and before `docker compose up`; the old server keeps running meanwhile.
# `crdt check` exits 0 also with findings, so this reads its output.
set -eu
nome=lumi-crdt-porta
nota='a versão nova não subiu e a atual continua no ar. Não rode `docker compose up` à mão (a imagem nova já tem o nome local): refaça o deploy da versão anterior'
limpa() { docker rm -f "$nome" >/dev/null 2>&1 || true; }
limpa
out=$(timeout -k 15 "${CRDT_PORTA_LIMITE:-900}" docker compose run --rm --no-deps -T --name "$nome" server crdt check --json </dev/null) || {
  limpa
  echo "::error::a checagem das notas falhou ou não terminou; $nota"
  exit 1
}
flat=$(printf '%s' "$out" | tr -d ' \t\r\n')
echo "checagem das notas: $flat"
for want in '"notes_refused":0[,}]' '"refused":[{][}]' '"peer_refused":[{][}]' '"alias_ahead":0[,}]'; do
  printf '%s' "$flat" | grep -Eq "$want" || {
    echo "::error::a versão nova recusaria notas guardadas (falta: $want); $nota"
    exit 1
  }
done
