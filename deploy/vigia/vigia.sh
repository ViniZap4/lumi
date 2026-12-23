#!/bin/sh
# Religa os serviços que ficaram presos numa rede que não existe mais (LUMI-401).
#
# server, web e admin dividem a pilha de rede do acompanhante do Tailscale
# (network_mode: service:ts-*). Quando o Docker ou o acompanhante reinicia, o
# serviço pode:
#   a) continuar rodando na rede antiga, que já morreu: 502 para sempre, e o
#      healthcheck dele passa, porque olha só o próprio 127.0.0.1;
#   b) não subir, porque o acompanhante ainda não estava de pé: o Docker anota
#      o erro e não tenta de novo, nem com restart: unless-stopped.
# O vigia reconhece só esses dois casos. Um serviço parado de propósito (para
# restaurar um backup, por exemplo) fica parado.
#
# VIGIA_PARES="acompanhante:serviço ..."   VIGIA_INTERVALO=segundos
set -u
PROJETO=${VIGIA_PROJETO:?}
PARES=${VIGIA_PARES:?}
INTERVALO=${VIGIA_INTERVALO:-10}
VISTO=/tmp/visto

id_de() {
  docker ps -aq --no-trunc --filter "label=com.docker.compose.project=$PROJETO" \
    --filter "label=com.docker.compose.service=$1" --filter "label=com.docker.compose.oneoff=False" | head -n 1
}

campo() { docker inspect -f "{{$2}}" "$1"; }

# Quando o contêiner partiu, em UTC e sem o Z: assim a ordem do texto é a do tempo.
partida() {
  d=$(campo "$1" .State.StartedAt) || return 1
  case "$d" in 2*T*Z) echo "${d%Z}" ;; *) echo "data inesperada: $d" >&2; return 1 ;; esac
}

# Diz por que o serviço $2 precisa ser religado ao acompanhante $1; nada = está
# bem. Falha (e ninguém é religado) quando não dá para saber.
motivo() {
  estado_ts=$(campo "$1" .State.Status) || return 1
  [ "$estado_ts" = running ] || return 0
  # Num deploy, o serviço pode ainda apontar para o acompanhante anterior: quem
  # resolve é o próprio deploy, que o recria.
  rede=$(campo "$2" .HostConfig.NetworkMode) || return 1
  [ "$rede" = "container:$1" ] || return 0
  estado=$(campo "$2" .State.Status) || return 1
  case "$estado" in
    running)
      # A rede nasce de novo a cada partida do acompanhante: quem partiu antes
      # dele está na rede anterior.
      ts=$(partida "$1") || return 1
      app=$(partida "$2") || return 1
      [ "$ts" != "$app" ] || return 0
      [ "$(printf '%s\n%s\n' "$ts" "$app" | LC_ALL=C sort | head -n 1)" != "$app" ] || echo "rede antiga"
      ;;
    exited|created)
      erro=$(campo "$2" .State.Error) || return 1
      case "$erro" in
        *"network namespace"*|*"non running container"*|*"non-running container"*) echo "não subiu sem o acompanhante" ;;
      esac
      ;;
  esac
}

# Só olha, para o deploy: todos os pares existem, rodam e estão na rede certa.
confere() {
  for par in $PARES; do
    ts=$(id_de "${par%%:*}"); app=$(id_de "${par##*:}")
    if [ -z "$ts" ] || [ -z "$app" ]; then echo "não achei o par $par"; return 1; fi
    for c in "$ts" "$app"; do partida "$c" >/dev/null || return 1; done
    [ "$(campo "$ts" .State.Status)" = running ] || { echo "${par%%:*} não está rodando"; return 1; }
    [ "$(campo "$app" .State.Status)" = running ] || { echo "${par##*:} não está rodando"; return 1; }
    [ "$(campo "$app" .HostConfig.NetworkMode)" = "container:$ts" ] || { echo "${par##*:} aponta para outro acompanhante"; return 1; }
    por=$(motivo "$ts" "$app") || return 1
    [ -z "$por" ] || { echo "${par##*:}: $por"; return 1; }
  done
}

ronda() {
  timeout 10 docker version >/dev/null 2>&1 || return 1
  for par in $PARES; do
    ts=$(id_de "${par%%:*}"); app=$(id_de "${par##*:}")
    # No meio de um deploy um dos dois pode faltar por um momento.
    if [ -z "$ts" ] || [ -z "$app" ]; then continue; fi
    por=$(motivo "$ts" "$app") || por=""
    if [ -z "$por" ]; then rm -f "$VISTO.$app"; continue; fi
    # Só age na segunda ronda seguida: dá tempo a quem já está resolvendo.
    if [ ! -e "$VISTO.$app" ]; then : > "$VISTO.$app"; continue; fi
    rm -f "$VISTO.$app"
    echo "$(date -u +%FT%TZ) religando ${par##*:}: $por"
    docker restart "$app" >/dev/null || echo "$(date -u +%FT%TZ) ${par##*:} não religou; tento de novo"
  done
}

if [ "${1:-}" = confere ]; then confere; exit; fi
[ $# -eq 0 ] || { echo "uso: vigia.sh [confere]" >&2; exit 2; }
trap 'exit 0' TERM INT
echo "$(date -u +%FT%TZ) vigiando $PARES a cada ${INTERVALO}s"
falhas=0
while :; do
  if ronda; then
    falhas=0; : > /tmp/ok
  else
    # Quando o Docker reinicia sem parar os contêineres (live-restore), o socket
    # é outro arquivo e o daqui morreu. Ao sair, o Docker religa este contêiner
    # com o socket novo.
    falhas=$((falhas + 1)); echo "$(date -u +%FT%TZ) o Docker não respondeu ($falhas)"
    [ "$falhas" -lt 3 ] || { echo "$(date -u +%FT%TZ) saindo, para voltar com o socket atual"; exit 1; }
  fi
  sleep "$INTERVALO" & wait $!
done
