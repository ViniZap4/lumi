# Vigia da rede dos acompanhantes do Tailscale (LUMI-401); ver vigia.sh.
# Só o cliente do Docker. A versão 27 fala com servidores mais novos e mais antigos.
FROM docker:27.5.1-cli@sha256:851f91d241214e7c6db86513b270d58776379aacc5eb9c4a87e5b47115e3065c
COPY vigia.sh /vigia.sh
ENTRYPOINT ["/bin/sh", "/vigia.sh"]
