#!/bin/sh
# Teste do vigia, num Docker descartável (nunca no de produção):
#   docker run -d --name t --privileged -e DOCKER_TLS_CERTDIR= docker:29-dind
#   tar -C deploy/vigia -cf - . | docker exec -i t sh -c 'mkdir /v && tar -C /v -xf -'
#   docker exec t sh /v/teste.sh
set -eu
[ -f /.dockerenv ] && pidof dockerd >/dev/null || { echo "rode dentro de um docker:dind descartável"; exit 1; }
cd /tmp
cat > c.yaml <<'Y'
name: tvigia
services:
  ts-app:
    image: nginx:1.30.7-alpine3.24
    restart: unless-stopped
    command: ["sh","-c","printf 'server{listen 8443;location /{proxy_pass http://127.0.0.1:80;}}' > /etc/nginx/conf.d/default.conf; exec nginx -g 'daemon off;'"]
  app:
    image: nginx:1.30.7-alpine3.24
    restart: unless-stopped
    network_mode: service:ts-app
    depends_on: [ts-app]
  vigia:
    build: /v
    network_mode: none
    restart: unless-stopped
    environment: {VIGIA_PROJETO: tvigia, VIGIA_PARES: "ts-app:app", VIGIA_INTERVALO: "2"}
    volumes: ["/run/meio.sock:/var/run/docker.sock"]
    tmpfs: [/tmp]
    read_only: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
Y
dc() { docker compose -f c.yaml "$@"; }
partiu() { docker inspect -f '{{.State.StartedAt}}' tvigia-app-1; }
responde() { dc exec -T ts-app wget -q -T 2 -O /dev/null http://127.0.0.1:8443/ 2>/dev/null; }
volta() { for _ in $(seq 1 20); do responde && return 0; sleep 1; done; return 1; }
confere() { dc exec -T vigia /bin/sh /vigia.sh confere; }
quieto() { a=$(partiu); sleep "$1"; [ "$a" = "$(partiu)" ]; }
ok() { echo "ok    $1"; }
nok() { echo "FALHA $1"; dc logs --tail 20 vigia; dc down -t 1 >/dev/null 2>&1; exit 1; }

# O vigia fala com o Docker por um socket no meio, que o teste pode trocar.
apk add -q socat
meio() { rm -f /run/meio.sock; socat UNIX-LISTEN:/run/meio.sock,fork,mode=660 UNIX-CONNECT:/var/run/docker.sock & MEIO=$!; sleep 1; }
meio
dc up -d --build --quiet-pull >/dev/null 2>&1; volta || nok "subida"
confere || nok "confere aceita um par saudável"; ok "confere aceita um par saudável"
quieto 40 || nok "serviço saudável não é tocado (20 rondas)"; ok "serviço saudável não é tocado (20 rondas)"
dc stop vigia >/dev/null 2>&1; docker restart -t 1 tvigia-ts-app-1 >/dev/null; sleep 1
responde && nok "o defeito se reproduz"; ok "o defeito se reproduz: preso à rede antiga"
dc run --rm -T vigia confere 2>&1 | grep -q "rede antiga" || nok "confere recusa a rede antiga"; ok "confere recusa a rede antiga"
dc start vigia >/dev/null 2>&1; volta || nok "rede antiga: volta sozinho"; ok "rede antiga: volta sozinho"
quieto 12 || nok "depois de voltar, não é religado de novo"; ok "depois de voltar, não é religado de novo"
docker stop -t 1 tvigia-app-1 tvigia-ts-app-1 >/dev/null; docker start tvigia-app-1 >/dev/null 2>&1 && nok "app não sobe sem o acompanhante"
sleep 6; docker start tvigia-ts-app-1 >/dev/null; volta || nok "não subiu sem o acompanhante: volta sozinho"; ok "não subiu sem o acompanhante: volta sozinho"
docker stop -t 1 tvigia-app-1 >/dev/null; docker restart -t 1 tvigia-ts-app-1 >/dev/null; sleep 12
[ "$(docker inspect -f '{{.State.Status}}' tvigia-app-1)" = exited ] || nok "parado de propósito fica parado"; ok "parado de propósito fica parado"
confere | grep -q "não está rodando" || nok "confere recusa serviço parado"; ok "confere recusa serviço parado"
dc start app >/dev/null 2>&1; volta || nok "app de volta"
kill $MEIO; sleep 1; meio; docker restart -t 1 tvigia-ts-app-1 >/dev/null
sleep 25; volta || nok "socket trocado: o vigia volta e religa"; confere || nok "socket trocado: confere"; ok "socket trocado (Docker reiniciado com live-restore): o vigia volta e religa"
dc down -t 1 >/dev/null 2>&1; echo "tudo certo"
