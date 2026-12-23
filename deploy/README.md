# Deploy do lumi pelo Gitea, no servidor de casa, com Tailscale

Pipeline que publica a **web**, a **API** (com Postgres) e o **painel de administração** do lumi no servidor de casa
(ZimaOS) a cada push na `main` do guarda-chuva no Gitea. Mesmo desenho do porvia
(ADR 0048 do porvia); as diferenças estão em [Desvios do porvia](#desvios-do-porvia).

- Workflow: [`.gitea/workflows/deploy.yml`](../.gitea/workflows/deploy.yml)
- Compose de produção: [`deploy/compose.prod.yaml`](compose.prod.yaml) (projeto fixo `lumi-prod`)
- Acompanhantes do Tailscale: [`deploy/tailscale/`](tailscale/) (config do Serve embutida na imagem)

Fora do deploy: TUI, site e Apple (não há runner macOS).

Quer rodar o lumi para uma empresa, na infraestrutura dela? Veja [Servidor de uma organização](#servidor-de-uma-organização).

## Como funciona

| Nó na tailnet | Serviço | Destino dentro do nó |
|---|---|---|
| `https://lumi.<tailnet>.ts.net` | web (nginx com o bundle Svelte) | `127.0.0.1:80` |
| `https://lumi-api.<tailnet>.ts.net` | lumi-server (REST + WebSocket) | `127.0.0.1:8080` |
| `https://lumi-admin.<tailnet>.ts.net` | painel de administração (`web-client/admin`, SvelteKit) | `127.0.0.1:3000` |

- Cada serviço público roda com `network_mode: service:<acompanhante>`: divide a pilha
  de rede com um contêiner do Tailscale que entra na tailnet como nó próprio, com HTTPS
  na 443 e certificado do Tailscale (`${TS_CERT_DOMAIN}` no Serve). Funnel desligado.
- **Nenhuma porta é publicada no host.** O Postgres só existe na rede interna do compose.
- O servidor escuta só em `127.0.0.1` (dentro do nó `lumi-api`), por isso
  `LUMI_REQUIRE_TLS=true` continua valendo: o TLS termina no Serve.
- A web é construída com `VITE_LUMI_SERVER_URL=https://lumi-api.<tailnet>.ts.net`
  (o WebSocket vira `wss://` automaticamente) e o servidor aceita só a origem
  `LUMI_ALLOWED_ORIGINS=https://lumi.<tailnet>.ts.net` (CORS e upgrade do WS).
- Migrações: one-shot `migrate` (CLI golang-migrate v4.19.1, mesma versão e mesma
  tabela `schema_migrations` da lib do servidor). `LUMI_AUTO_MIGRATE=false`.
- `vaults-init` ajusta o dono do volume das vaults para o usuário nonroot do servidor.
- O painel fala com a API de administração do servidor (`LUMI_ADMIN_ADDR=0.0.0.0:8081`)
  pela rede do compose, em `http://ts-api:8081` (o servidor divide a rede com `ts-api`).
  Detalhes em [Painel de administração](#painel-de-administração).
- Antes de cada deploy (se o banco já existe), `backup` grava em um volume um
  `pg_dump` e um `tar.gz` das vaults, guardando os 7 mais recentes de cada.

### Passos do job
1. Confere se as variáveis e os segredos da organização existem (falha com a lista do que falta).
2. Clona o guarda-chuva por `LAN_GIT_URL` (o Gitea se anuncia aos jobs como
   `http://gitea:3000`, que não resolve), com o token do job; valida que o commit está
   no histórico da `main`. Os submódulos `server` e `web-client` vêm por SSH
   (`LAN_GIT_SSH_URL`) com uma chave de deploy somente leitura; a troca
   `https://github.com/ViniZap4/` → `ssh://.../lumi/` vale só dentro do job.
   O submódulo aninhado `server/third_party/y-crdt` vem do GitHub público (ou de
   `YCRDT_GIT_URL`, se definido).
3. **Portão de CI**: recusa o deploy se o CI de `server` ou `web-client` não estiver verde
   no SHA exato que o commit do guarda-chuva fixa (ver [Portão de CI](#portão-de-ci)).
4. `docker compose build --pull` no Docker do próprio servidor (sem registro).
5. Backup, `docker compose up -d --remove-orphans`, espera `/readyz` da API,
   `/admin/healthz` do listener de administração, a página da web e o `/healthz` do painel
   responderem por dentro dos acompanhantes, mostra `tailscale serve status` dos três nós.
   Por último, o `vigia` confere se cada serviço está na rede do seu acompanhante; se não, o
   job falha com a versão já no ar.
6. Limpeza da chave SSH e do cabeçalho de autenticação.

## Segredos e variáveis (organização `lumi` no Gitea)

Configuração → Ações → Segredos / Variáveis **da organização**, nunca no repositório.
O Gitea recusa nomes começando com `GITEA_`.

### Segredos
| Nome | Obrigatório | O que é | Como obter |
|---|---|---|---|
| `DEPLOY_SSH_KEY` | sim | Chave privada SSH (ed25519) só leitura para clonar `lumi-server` e `lumi-web` | `ssh-keygen -t ed25519 -N '' -C lumi-deploy -f lumi_deploy`; a pública vai como **chave de deploy somente leitura** em `lumi/lumi-server` e `lumi/lumi-web`; a privada (arquivo inteiro) vira o segredo |
| `TS_OAUTH_SECRET` | sim | Segredo de um cliente OAuth do Tailscale que registra os nós | Admin do Tailscale → Settings → OAuth clients: escopo **Auth Keys (write)**, tag `tag:lumi`. Copie o *client secret* (`tskey-client-...`) |
| `LUMI_DB_PASSWORD` | sim | Senha do Postgres (usuário `lumi`) | `openssl rand -hex 32` (o job exige 16+ caracteres em `[A-Za-z0-9._~-]`, porque a senha entra crua na URL) |
| `CI_STATUS_TOKEN` | recomendado | Token do Gitea que só lê `lumi/lumi-server` e `lumi/lumi-web`, usado pelo [portão de CI](#portão-de-ci) para consultar o status de commit | Gitea → Configurações do usuário → Aplicações → *Gerar token*, escopo **repository: leitura** (nada mais). Sem ele o portão roda as suítes de teste no job (mais lento) |
| `LUMI_ADMIN_USERNAME` | não | Admin criado no primeiro boot (só se a tabela de usuários estiver vazia) | Escolha livre; defina junto com o de baixo |
| `LUMI_ADMIN_PASSWORD` | não | Senha desse admin | Gerenciador de senhas. Depois do primeiro deploy, apague os dois e redeploye |

### Variáveis
| Nome | Obrigatória | Exemplo | O que é |
|---|---|---|---|
| `LAN_GIT_URL` | sim | `http://192.168.68.54:3001` | Endereço HTTP do Gitea alcançável de dentro do job (sem `/` no fim). Preferir o IP da rede local; o da tailnet (`http://100.66.72.35:3001`) só funciona se o contêiner do job rotear para a tailnet |
| `LAN_GIT_SSH_URL` | sim | `ssh://git@192.168.68.54:2222` | Base SSH do Gitea na rede local, sem a organização (o job acrescenta `/lumi/`) |
| `GIT_SSH_KNOWN_HOSTS` | sim | `[192.168.68.54]:2222 ssh-ed25519 AAAA...` | Chave do servidor SSH do Gitea, fixada: `ssh-keyscan -p 2222 -t ed25519 192.168.68.54` (confira a impressão digital no Gitea antes) |
| `TAILNET_DOMAIN` | sim | `tail1234.ts.net` | Nome da tailnet (Admin do Tailscale → DNS → Tailnet name) |
| `YCRDT_GIT_URL` | não | `ssh://git@192.168.68.54:2222/lumi/y-crdt.git` | Espelho do y-crdt, se não quiser depender do GitHub no build |
| `LUMI_REGISTRATION` | não | `invite-only` | `invite-only` (padrão) ou `open` |
| `LUMI_PUBLIC_BASE_URL` | não | `https://lumi-api.tail1234.ts.net` | Identidade de federação e base dos links de convite. Padrão: a URL da API |
| `LUMI_TOS_VERSION` / `LUMI_PRIVACY_VERSION` | não | `2026-04-28` | Liga o registro de consentimento no cadastro (os dois juntos) |
| `LUMI_LOG_LEVEL` | não | `info` | `debug`, `info`, `warn`, `error` |

## Antes da primeira execução

1. **Remotes**: o guarda-chuva e os repositórios `lumi-server` e `lumi-web` precisam
   existir na organização `lumi` do Gitea com as mesmas versões referenciadas pelos
   ponteiros dos submódulos (faça push dos submódulos antes do guarda-chuva).
2. **Chave de deploy**: gere e cadastre como descrito em `DEPLOY_SSH_KEY`.
3. **Tailscale**:
   - Na política da tailnet, declare a tag e quem pode aplicá-la, e libere só a 443:
     ```jsonc
     "tagOwners": { "tag:lumi": ["autogroup:admin"] },
     // ACL (ou grants equivalentes):
     { "action": "accept", "src": ["autogroup:member"], "dst": ["tag:lumi:443"] }
     ```
   - HTTPS e MagicDNS ligados (Admin → DNS → HTTPS Certificates).
   - Crie o cliente OAuth com a tag `tag:lumi` (o do porvia só pode aplicar `tag:porvia`).
   - Garanta que não há outro nó chamado `lumi`, `lumi-api` ou `lumi-admin` (senão vira `lumi-1`).
4. **Segredos e variáveis** da organização (tabelas acima), incluindo `CI_STATUS_TOKEN`
   para o portão de CI consultar o Gitea em vez de rodar as suítes no job.
5. **Runner**: o `zima-runner` (rótulo `ubuntu-latest`) precisa enxergar a organização `lumi`
   (runner de instância, ou registrar outro runner na organização).
6. **Ações habilitadas** no repositório `lumi/lumi` (Configurações → Unidades → Ações).
7. Disparo: push na `main` ou Ações → deploy → *Run workflow* (deixe `ref` vazio).

O primeiro pedido HTTPS a cada nó demora (~20–30 s) pela emissão do certificado.

## Quando a máquina reinicia

`server`, `web` e `admin` usam a rede do acompanhante do Tailscale. Depois que o Docker ou a
máquina reinicia, um deles pode ficar preso à rede antiga (502, com o healthcheck verde) ou
nem subir. O serviço `vigia` ([`deploy/vigia/vigia.sh`](vigia/vigia.sh)) olha isso a cada 10 s
e religa quem ficou preso; em geral, em menos de um minuto. Um serviço parado de propósito
continua parado. Para restaurar um backup, pare também o `vigia`: assim nada religa o
servidor no meio da restauração. O próximo deploy o traz de volta.

- Ver o que ele fez: `docker compose -p lumi-prod logs vigia`.
- Se o Docker reinicia sem parar os contêineres, o vigia perde o contato por um momento e
  volta sozinho. Se "o Docker não respondeu" se repete sem parar, ele não está alcançando o
  Docker.
- Ele usa o socket do Docker, que equivale a root no servidor. Por isso não tem rede, não
  escuta nada e só roda o script da imagem. O socket vem da pasta `/run` da máquina, montada
  só para leitura: o runner do Gitea troca `/var/run/docker.sock` pelo socket temporário do
  job, que some depois do deploy (em 22/12/2026 isso deixou o vigia parado sem aviso).
- Cada deploy mostra no log, antes do backup, o que estava rodando desde o anterior: `vigia`
  fora de `running` ali quer dizer que ninguém estava religando os serviços.

**Testes na mesma máquina.** Os jobs de CI rodam no servidor de produção. Todo workflow novo
precisa de poucos processadores, um teto de memória e prioridade baixa em `container.options`
(`--cpuset-cpus 0-3 --cpu-shares 128 --memory … --memory-swap … --pids-limit 4096`), como os
atuais: em 22/12/2026 a máquina reiniciou sozinha com a carga dos testes. O passo
`machine` mostra no log a memória, o disco e há quanto tempo a máquina está ligada.

## Portão de CI

O deploy só segue se o CI de cada submódulo publicado (`server` → `lumi/lumi-server`,
`web-client` → `lumi/lumi-web`) estiver **verde no SHA exato** que o commit do guarda-chuva
fixa. TUI, site e Apple não entram no deploy e não são conferidos aqui. O script é
[`deploy/ci-gate.sh`](ci-gate.sh); a etapa `portão de CI` do workflow o chama logo depois
do checkout, antes de construir qualquer imagem. Vale também para o rollback por `ref`.

Para cada submódulo, o portão lê o SHA fixado (`git ls-tree HEAD server`) e consulta o
status combinado do commit no Gitea
(`GET /api/v1/repos/lumi/<repo>/commits/<sha>/status`, com `CI_STATUS_TOKEN`):

| Status no Gitea | O que o portão faz |
|---|---|
| `success` | segue |
| `failure`, `error`, `warning` | **recusa o deploy**, sem fallback: vermelho é vermelho |
| `pending` | espera (consulta a cada 20 s) até 25 min no total, somando os submódulos; se continuar pendente, recusa |
| só `skipped` | trata como sem status (fallback abaixo) |
| nenhum status, API fora do ar, sem token ou HTTP ≠ 200 | **fallback**: roda a suíte do submódulo no próprio job; se falhar, recusa |

- O fallback constrói o estágio de build do Dockerfile do submódulo (`builder` do servidor e
  da web, `build` do painel) e roda dentro dele, sem rede, o mesmo que o CI roda: gofmt,
  `go vet` e `go test -race` no servidor; `svelte-check` e vitest na web e no painel. As
  camadas ficam no cache e a etapa de build seguinte as reaproveita; as imagens de teste
  são apagadas no fim.
- Nenhum status costuma significar que o SHA fixado não foi a ponta de um push (o CI do
  Gitea roda só na ponta), ou que o CI do submódulo ainda nem começou.
- A falha sempre sai como `::error::` com o submódulo, o repositório, o SHA, o estado e os
  contextos (ex.: `ci / test (push): failure`), e a última linha resume quem bloqueou.
- **Como destravar**: corrija o CI no submódulo, faça push nos dois remotes, atualize o
  ponteiro no guarda-chuva e faça push de novo. Para voltar no tempo, rode o rollback com um
  `ref` cujos submódulos tenham CI verde. Não há opção de pular o portão.
- Ordem de push: submódulos primeiro (o CI deles começa), depois o guarda-chuva. Se o
  guarda-chuva chegar antes de o CI terminar, o portão espera.
- Testar o portão sem Docker nem rede (Gitea simulado em python3, inclusive uma falha
  forçada): `sh deploy/test-ci-gate.sh`.

## Painel de administração

Painel web (`web-client/admin`, SvelteKit com servidor Node) para a API de administração
do servidor (`server/docs/ADMIN.md`): visão geral, usuários, sessões, cofres, federações,
tokens e auditoria. Mesmo desenho do painel do porvia (ADR 0037 de lá).

### Primeiro acesso
O painel aceita duas formas de entrar:

- **Usuário e senha (padrão).** Contas marcadas como administradoras do servidor
  (`server_admin`) entram com o próprio usuário e senha. O admin criado no primeiro boot
  (`LUMI_ADMIN_USERNAME`) já é administrador. Num servidor que já existia antes da
  migração 0009, o boot marca esse admin se a senha dele ainda for `LUMI_ADMIN_PASSWORD`;
  senão, ou para outras contas:
  ```sh
  docker compose -p lumi-prod exec server /lumi-server admin grant <usuário>
  docker compose -p lumi-prod exec server /lumi-server admin list
  docker compose -p lumi-prod exec server /lumi-server admin revoke <usuário>   # recusa o último
  ```
  Abra `https://lumi-admin.<tailnet>.ts.net` (de um aparelho da tailnet), aba **Usuário**.
  Vale o mesmo limite e bloqueio do login do app (10 senhas erradas bloqueiam a conta por
  um tempo; `user unlock <usuário>` libera). A sessão (`lps_…`) dura até 12 h e
  **"Sair" a revoga no servidor**. Perder a marca, ser desativado ou trocar a senha
  encerra as sessões de admin da conta na hora.
- **Token (`lpa_…`).** Para scripts ou quando nenhuma conta for admin. Só nasce no terminal:
  ```sh
  docker compose -p lumi-prod exec server /lumi-server token create painel
  # validade padrão de 30 dias; para outra: ... token create painel --ttl 7d
  ```
  O token sai **uma única vez** no stdout; cole na aba **Token**. "Sair" encerra só a
  sessão do painel, não o token.

- Nos dois casos o painel guarda a credencial **só na memória do processo do painel**;
  o navegador recebe apenas um cookie de sessão aleatório (`__Host-lumi_admin`,
  HttpOnly, Secure, SameSite=Strict, 12 h no máximo). Reiniciar o contêiner `admin`
  (ou um deploy) desloga todo mundo.
- As sessões abertas com usuário e senha aparecem na página **Tokens** (tipo "sessão",
  com a conta) e podem ser encerradas ali ou com `token revoke <id>`.
- Ações destrutivas pedem digitar o nome do alvo; apagar um usuário dono de cofres pede
  uma segunda confirmação com a lista dos cofres que vão junto.

### Trocar e revogar
- **Girar:** crie o novo (`token create painel-2026-12`), entre com ele e revogue o
  antigo na página **Tokens** do painel (pede o nome do token) ou no terminal.
- **Revogar pelo terminal** (também quando o painel estiver fora):
  ```sh
  docker compose -p lumi-prod exec server /lumi-server token list
  docker compose -p lumi-prod exec server /lumi-server token revoke <id>
  ```
  A revogação vale na próxima chamada: o painel recebe `401` e encerra a sessão.
- Tudo que o painel muda fica na auditoria (`admin.*`, com o token ou a sessão usada e o IP do
  aparelho), visível na página **Auditoria** e no log do servidor (`component=admin`).

### Exposição (sem ilusão de isolamento)
- O listener de administração escuta em `0.0.0.0:8081` **dentro da pilha de rede do
  nó `lumi-api`**, sem TLS e sem porta publicada no host. O painel chega nele pela rede
  do compose; os outros contêineres do projeto também chegariam.
- Com `TS_USERSPACE=true`, o tailscaled entrega no `127.0.0.1` do contêiner **toda**
  conexão que chega no IP do nó, em qualquer porta. Então bind em loopback **não isola**
  nada da tailnet: qualquer aparelho da tailnet alcança `lumi-api:8081` (a API de
  administração, em HTTP puro) e `lumi-admin:3000` (o painel, em HTTP puro: num navegador
  a origem não confere e o cookie `Secure` não vai, mas um cliente como o curl forja o
  `Origin`; de todo jeito, sem um token válido não se passa da entrada), a menos que a política da
  tailnet limite `tag:lumi` à porta 443 (a ACL sugerida acima faz isso; sem ela, vale a
  política padrão). **Risco aceito pelo dono:** a tailnet só tem aparelhos dele.
  Mesmo assim, a API exige um token `lpa_` de 256 bits e limita as falhas por IP.
- O servidor só acredita no `X-Forwarded-For` vindo de `172.16.0.0/12` (a rede do
  compose, onde está o painel). Conexões entregues pelo tailscaled chegam de
  `127.0.0.1`, fora da lista, e não conseguem forjar o IP da auditoria. O painel lê o IP
  do aparelho do `X-Forwarded-For` escrito pelo Serve (`ADDRESS_HEADER`, `XFF_DEPTH=1`);
  quem alcança `lumi-admin:3000` direto pela tailnet poderia forjar esse valor no limite
  de entrada do painel e na auditoria.
- O servidor avisa no log, a cada partida, que a API de administração escuta fora do
  loopback sem TLS: esperado aqui.
- Comprometer o painel dá o que o token dá, até ele expirar ou ser revogado no terminal.

## Rollback

Ações → **deploy** → *Run workflow* no branch `main`, com `ref` = SHA ou tag do
guarda-chuva que estava bom. O job recusa refs fora do histórico da `main`.
O commit do guarda-chuva fixa as versões de servidor e web que funcionam juntas.

**Banco:** as migrações não são revertidas automaticamente. Se a versão nova aplicou
uma migração incompatível com a antiga, restaure o dump anterior:

```sh
cd <checkout do guarda-chuva no servidor>
export TAILNET_DOMAIN=... LUMI_DB_PASSWORD=... TS_OAUTH_SECRET=...
docker compose -f deploy/compose.prod.yaml stop vigia server
docker compose -f deploy/compose.prod.yaml --profile ops run --rm --entrypoint sh backup -c \
  'ls -1t /backups; pg_restore -h postgres -U lumi -d lumi --clean --if-exists /backups/db-AAAAMMDD-HHMMSS.dump'
# vaults, se necessário (o volume de vaults está read-only no serviço backup; use um contêiner próprio):
docker run --rm -v lumi-prod_vaults:/vaults -v lumi-prod_backups:/backups:ro alpine:3.24.4 \
  sh -c 'tar -C /vaults -xzf /backups/vaults-AAAAMMDD-HHMMSS.tar.gz'
```
Depois rode o deploy da versão desejada.

**Voltar para `67133b5` depois da versão dos quadros com id novo (sem migração).** O servidor
antigo lista em `/changes`, para quem não tem acesso, o título de quadros que estão em pasta
restrita. Por isso são dois roteiros, provados de ida e volta em 23/12/2026:

1. Com o servidor novo parado e antes de o antigo subir:

```sh
docker compose -f deploy/compose.prod.yaml stop vigia server
docker compose -f deploy/compose.prod.yaml exec -T postgres sh -c \
  'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < deploy/quadros-voltar.sql
```

2. Rode o deploy da versão antiga. Quem estava desatualizado vê o quadro sumir e voltar como novo.
3. Antes de subir de novo a versão nova: pare `vigia` e `server` (o antigo), rode do mesmo
   jeito `deploy/quadros-restaurar.sql` e só então faça o deploy. Sem ele, um arquivo antigo de
   quadro restrito poderia ser importado aberto. Se as contagens não fecharem, nada muda e a
   tabela `volta_quadros` fica. Se `ids_antigos_em_uso` não for 0, veja essas notas.

A tabela `volta_quadros` guarda títulos restritos. Se a versão nova não for voltar, apague-a:
`DROP TABLE volta_quadros;`.

**Voltar para antes dos pedidos de acesso (migração 0031, 22/12/2026).** O serviço `migrate`
da versão antiga não conhece a 0031 e para com erro; o servidor antigo então não sobe. Se o
problema for só da web, publique um commit novo com o ponteiro antigo de `web-client` e deixe
o servidor como está. Para voltar o servidor sem perder dados novos, antes do rollback:

1. No painel, desligue a criação automática de contas (JIT) dos provedores, se houver alguém
   bloqueado ou algum provedor com regras por domínio: a volta apaga as regras, os pedidos e
   os **bloqueios**, e o JIT volta a decidir sozinho.
2. No servidor, com as variáveis exportadas como acima e ainda na versão nova. Só siga para o
   `down 1` se o `version` responder `31`, e rode o `down 1` uma vez só:

```sh
docker compose -f deploy/compose.prod.yaml stop vigia server
docker compose -f deploy/compose.prod.yaml run --rm --no-deps migrate \
  'exec migrate -path /migrations -database "$LUMI_DATABASE_URL" version'
docker compose -f deploy/compose.prod.yaml run --rm --no-deps migrate \
  'exec migrate -path /migrations -database "$LUMI_DATABASE_URL" down 1'
```
3. Rode o deploy da versão antiga.

## Como verificar

- No log do job: `tailscale serve status` dos três nós e a tabela `docker compose ps`
  com `server`, `web`, `admin`, `postgres`, `ts-api`, `ts-web`, `ts-admin` em `running`.
- De um aparelho na tailnet:
  ```sh
  curl -fsS https://lumi-api.<tailnet>.ts.net/healthz   # {"status":"ok"}
  curl -fsS https://lumi-api.<tailnet>.ts.net/readyz    # {"status":"ok"} (banco ok)
  curl -fsSI -H 'Origin: https://lumi.<tailnet>.ts.net' https://lumi-api.<tailnet>.ts.net/healthz \
    | grep -i access-control-allow-origin                 # CORS da web
  ```
  e abra `https://lumi.<tailnet>.ts.net` no navegador, faça login e edite uma nota
  (testa REST + WebSocket). Para o painel, crie um token e entre em
  `https://lumi-admin.<tailnet>.ts.net` (ver [Painel de administração](#painel-de-administração)).
- No servidor: `docker compose -p lumi-prod logs --tail 100 server`.

## Segurança

- O runner é root com o socket do Docker do host: qualquer workflow da instância controla a
  máquina. Organização e repositórios privados, só o dono com acesso.
- Deploy só da `main`, nunca de pull request; `ref` do rollback validado (regex e
  ancestralidade na `main`); entradas do usuário nunca interpoladas direto no shell.
- O deploy só sobe SHAs de submódulo com CI verde ([Portão de CI](#portão-de-ci)). O
  `CI_STATUS_TOKEN` só lê os repositórios; vazado, não altera nada.
- Segredos só via ambiente das etapas, sem `set -x` e sem `docker compose config` no job
  (imprimiria os valores). A senha do banco não aparece em linha de comando de contêiner.
- Imagens base fixadas por versão exata; nenhuma ação de terceiros (o checkout é feito com git).
- Os nomes `lumi`, `lumi-api` e `lumi-admin` + o nome da tailnet ficam em logs públicos de certificados
  (Certificate Transparency). Não revelam dados, só que os nós existem.
- O segredo OAuth só consegue registrar nós com `tag:lumi`.

## Desvios do porvia

- **Compose de produção próprio** (`deploy/compose.prod.yaml`) em vez de `include` dos
  compose dos submódulos: o `docker-compose.yml` do guarda-chuva é de desenvolvimento
  (senha padrão `lumi`, portas no host) e o de `server/` publica o Postgres na 5432.
- **Nome do projeto `lumi-prod`**, não `lumi`: o `docker-compose.yml` sem `name:` assume o
  nome do diretório (`lumi`) e os volumes poderiam colidir.
- **Sem entrada de reserva na rede local**: a API escuta só em loopback dentro do nó e
  `LUMI_REQUIRE_TLS=true`; a web não teria HTTPS na LAN. Só tailnet.
- **Segredos via ambiente da etapa**, sem gravar `.env` em disco.
- **Falha explícita** se faltar configuração (o porvia sobe parcialmente e sai com sucesso).
- **Migração e dono das vaults em one-shots** porque a imagem atual do servidor não traz
  `migrations/` nem `/vaults` com dono nonroot (patch proposto ao `lumi-server`).
- **Backup inclui as vaults** (os markdown são a fonte da verdade), não só o banco.
- **Rollback por `ref`** validado contra a `main` (o porvia usa só o disparo manual do branch).
- **Painel só com token do terminal:** o lumi não tem contas de admin com senha nem
  assistente de primeira configuração (ADR 0038 do porvia); entra-se sempre com um
  `lpa_`, e "Sair" não o revoga. O painel é um app à parte dentro de `web-client/admin`
  (o cliente web é um Vite+Svelte simples), com imagem própria construída pelo deploy.

## Servidor de uma organização

Guia para rodar o lumi para uma empresa na **infraestrutura dela**, sem Tailscale e sem o
pipeline do Gitea acima. O desenho: um proxy reverso com TLS na frente, o servidor, o
Postgres e (opcionalmente) a web e o painel em uma rede interna do compose. Só o proxy
publica portas. Os contratos estão em `docs/SPEC-ENTERPRISE.md` e `server/docs/ADMIN.md`;
aqui está só a operação.

O passo a passo em ordem, com as decisões de cada camada e a lista de verificação para entrar em produção, está em [`ORGANIZACAO.md`](./ORGANIZACAO.md).

Nada abaixo exige organização ou SSO. Comece simples e ligue cada camada quando precisar
([Comece sem organização e sem SSO](#comece-sem-organização-e-sem-sso)).

### 1. Requisitos

- Um host Linux com Docker e o plugin Compose, 2 vCPU e 2 GB de RAM para começar (as
  vaults e o Postgres crescem com o uso).
- Três nomes DNS com certificado público (ou da CA interna da empresa), por exemplo
  `lumi.empresa.example` (web), `lumi-api.empresa.example` (API e WebSocket) e, se usar,
  `lumi-admin.empresa.example` (painel).
- Um checkout do guarda-chuva **numa versão fixada**, com submódulos:
  ```sh
  git clone --recurse-submodules <url do guarda-chuva> lumi && cd lumi
  git checkout vX.Y.Z && git submodule update --init --recursive
  ```
  O servidor usa cgo com a yrs: a imagem é construída pelo `server/Dockerfile`, não
  baixada pronta.

### 2. Compose sem Tailscale

Parta do `deploy/compose.prod.yaml` e tire dele os serviços `ts-*`, o `network_mode:
service:…` e o `TS_*`. O que muda em relação a ele:

- o servidor passa a escutar em `0.0.0.0` dentro da rede do compose e **não publica
  porta**; como o bind deixa de ser loopback, o servidor só sobe com
  `LUMI_REQUIRE_TLS=false` (ele recusa a partida com código 80 caso contrário). O TLS é do
  proxy;
- só o proxy publica 80 e 443;
- a rede tem sub-rede fixa, para o servidor saber de quais proxies aceitar o
  `X-Forwarded-For`.

Esqueleto (`deploy/compose.org.yaml`, copie e ajuste; o `migrate`, o `vaults-init` e o
`backup` são os mesmos do `compose.prod.yaml`):

```yaml
name: lumi-org

networks:
  lumi:
    ipam:
      config: [{subnet: 172.28.0.0/24}]

services:
  postgres:            # igual ao compose.prod.yaml, na rede lumi
    image: postgres:16.16-alpine3.24
    environment:
      POSTGRES_USER: lumi
      POSTGRES_DB: lumi
      POSTGRES_PASSWORD: ${LUMI_DB_PASSWORD:?defina LUMI_DB_PASSWORD}
      POSTGRES_INITDB_ARGS: --auth-host=scram-sha-256
    volumes: [pgdata:/var/lib/postgresql/data]
    networks: [lumi]
    restart: unless-stopped

  server:
    build: {context: ../server}
    image: lumi-server:local
    networks: [lumi]
    environment:
      LUMI_DATABASE_URL: postgres://lumi:${LUMI_DB_PASSWORD}@postgres:5432/lumi?sslmode=disable
      LUMI_ROOT: /vaults
      LUMI_BIND_ADDR: 0.0.0.0
      LUMI_PORT: "8080"
      LUMI_REQUIRE_TLS: "false"            # o TLS termina no proxy
      LUMI_AUTO_MIGRATE: "false"           # o one-shot migrate cuida disso
      LUMI_PUBLIC_BASE_URL: https://lumi-api.empresa.example
      LUMI_ALLOWED_ORIGINS: https://lumi.empresa.example
      LUMI_TRUSTED_PROXIES: 172.28.0.0/24  # quem pode escrever X-Forwarded-For
      LUMI_REGISTRATION: invite-only
      LUMI_LOG_FORMAT: json
      LUMI_ADMIN_ADDR: 0.0.0.0:8081        # API de administração, sem porta publicada
      LUMI_ADMIN_TRUSTED_PROXIES: 172.28.0.0/24
      LUMI_SECRET_KEY_FILE: /run/secrets/lumi_secret_key
      # primeiro boot, depois apague (seção 5):
      LUMI_ADMIN_USERNAME: ${LUMI_ADMIN_USERNAME:-}
      LUMI_ADMIN_PASSWORD: ${LUMI_ADMIN_PASSWORD:-}
    secrets: [lumi_secret_key]
    volumes: [vaults:/vaults]
    depends_on:
      postgres: {condition: service_healthy}
      migrate: {condition: service_completed_successfully}
      vaults-init: {condition: service_completed_successfully}
    healthcheck:
      test: ["CMD", "/lumi-server", "version"]
    restart: unless-stopped

  web:
    build:
      context: ../web-client
      args: {VITE_LUMI_SERVER_URL: "https://lumi-api.empresa.example", VITE_LUMI_SERVER_LOCKED: "true"}
    image: lumi-web:local
    networks: [lumi]
    restart: unless-stopped

  admin:               # opcional
    build:
      context: ../web-client/admin
      args: {LUMI_ADMIN_ORIGIN: "https://lumi-admin.empresa.example"}
    image: lumi-admin:local
    networks: [lumi]
    environment:
      LUMI_ADMIN_API_URL: http://server:8081
      HOST: 0.0.0.0
      PORT: "3000"
      ADDRESS_HEADER: x-forwarded-for
      XFF_DEPTH: "1"
    restart: unless-stopped

  proxy:
    image: caddy:<versão fixada>
    networks: [lumi]
    ports: ["80:80", "443:443"]
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy-data:/data
    restart: unless-stopped

secrets:
  lumi_secret_key:
    file: ./secrets/lumi_secret_key        # modo 0400, fora do git

volumes: {pgdata: {}, vaults: {}, backups: {}, caddy-data: {}}
```

O `migrate`, o `vaults-init` e o `backup` também entram na rede `lumi`. Pontos que o esqueleto não repete e que você deve copiar do `compose.prod.yaml`: os
serviços `migrate` (imagem `migrate/migrate:v4.19.1`, `up` na tabela `schema_migrations`),
`vaults-init` (dono `65532:65532` e modo `700` no volume das vaults, porque a imagem roda
como `nonroot`), o `backup` do perfil `ops`, o endurecimento (`read_only`, `cap_drop:
[ALL]`, `no-new-privileges`) e o `logging` com rotação.

`LUMI_TRUSTED_PROXIES` e `LUMI_ADMIN_TRUSTED_PROXIES` aceitam uma lista de CIDRs; ponha só
a sub-rede do proxy e do painel. Um valor largo demais deixa qualquer um forjar o IP que
entra nos limites de tentativas e na auditoria.

### 3. Proxy reverso com TLS

Exemplo de `Caddyfile` (o Caddy emite e renova os certificados públicos sozinho; com CA
interna, aponte o `tls` para os arquivos). WebSocket passa sem configuração extra no
`reverse_proxy`.

```caddyfile
lumi.empresa.example {
	reverse_proxy web:80
}

lumi-api.empresa.example {
	request_body { max_size 40MB }          # acima de LUMI_MAX_FILE_MB (padrão 25)
	reverse_proxy server:8080
}

lumi-admin.empresa.example {
	@fora not remote_ip 10.0.0.0/8          # só a rede de administração
	respond @fora 403
	reverse_proxy admin:3000
}
```

- Qualquer proxy serve (nginx, Traefik, o balanceador da empresa), desde que repasse
  `Upgrade`/`Connection` (WebSocket), escreva `X-Forwarded-For` e não corte conexões
  ociosas antes de uns 60 s (o feed SSE manda um ping a cada 25 s).
- **Nunca publique a porta 8081 (API de administração) nem o `LUMI_METRICS_ADDR`.** Sem
  TLS e sem proxy, só a rede do compose os alcança.
- A web é construída com `VITE_LUMI_SERVER_URL`: mudou o nome da API, reconstrua a imagem.
- `VITE_LUMI_SERVER_LOCKED=true` fixa esse servidor: a web não mostra o endereço, não deixa adicionar outro e não fala
  com nenhum outro servidor lumi. Sem ela (padrão `false`), o endereço é só uma sugestão na tela de entrada.
- O CSP da web está em `index.html` e em `web-client/nginx.conf` e já permite `https:` e
  `wss:` para a API; não precisa de ajuste por organização.

### 4. Variáveis de ambiente

Confira cada uma no `server/cmd/lumi-server` (a lista completa de leitura do servidor).
Obrigatórias e importantes para uma organização:

| Variável | Necessária | O que faz |
|---|---|---|
| `LUMI_DATABASE_URL` | sim | URL do Postgres (a senha vai na URL: use só `[A-Za-z0-9._~-]`) |
| `LUMI_ROOT` | sim | diretório das vaults (os markdown, fonte da verdade) |
| `LUMI_PUBLIC_BASE_URL` | sim, na prática | URL pública da API: identidade de federação, base dos links de convite, endereço de retorno do SSO (`<url>/api/auth/sso/<id>/callback`) |
| `LUMI_ALLOWED_ORIGINS` | sim | origens da web aceitas (CORS e upgrade do WebSocket), separadas por vírgula. Uma `Origin` fora da lista é recusada |
| `LUMI_REQUIRE_TLS` | sim | `false` atrás do proxy (ver acima); o padrão `true` exige bind em loopback |
| `LUMI_BIND_ADDR`, `LUMI_PORT` | não | padrão `0.0.0.0` e `8080` |
| `LUMI_AUTO_MIGRATE` | não | padrão `false`; use o one-shot `migrate` ou `lumi-server migrate up` |
| `LUMI_REGISTRATION` | não | `invite-only` (padrão) ou `open` |
| `LUMI_SECRET_KEY` ou `LUMI_SECRET_KEY_FILE` | para SSO e MFA | base64 de 32 bytes (`openssl rand -base64 32`). Sela os segredos dos provedores e as sementes TOTP. **Defina um só dos dois** (os dois juntos é erro). Só essa variável tem versão `_FILE` e só ela e `…_PREVIOUS` (rotação) são lidas assim; `LUMI_DATABASE_URL`, `LUMI_ADMIN_PASSWORD` etc. não têm `_FILE` |
| `LUMI_SECRET_KEY_PREVIOUS` | só na rotação | a chave antiga; depois rode `lumi-server secrets rotate` e remova-a |
| `LUMI_TRUSTED_PROXIES` | atrás de proxy | CIDRs dos proxies cujo `X-Forwarded-For` vale (IP do cliente no login SSO e no device flow) |
| `LUMI_ADMIN_ADDR`, `LUMI_ADMIN_TRUSTED_PROXIES` | para o painel e a API de admin | listener de administração (nunca igual ao público) |
| `LUMI_FEDERATION_ALLOWED_CIDRS` | só em federação por rede privada | CIDRs privados que a federação pode discar (padrão: só endereços públicos, https). Veja a [seção 9](#9-federação-entre-dois-sites) |
| `LUMI_FEDERATION_OPERATORS` | não | usuários locais que podem entrar em livros remotos (padrão: o admin do primeiro boot) |
| `LUMI_SSO_ALLOWED_CIDRS` | só com IdP em rede privada | CIDRs privados que as chamadas ao IdP podem alcançar (padrão: só endereços públicos, https) |
| `LUMI_WEB_BASE_URL` | não | origem da web para a página do device flow (padrão: a primeira de `LUMI_ALLOWED_ORIGINS`) |
| `LUMI_MFA_POLICY` | não | `off`, `optional`, `required` ou `required_for_admins`; sem `LUMI_SECRET_KEY` ninguém consegue cadastrar TOTP e a política não é aplicada (o servidor avisa no log) |
| `LUMI_AUDIT_RETENTION_DAYS`, `LUMI_AUDIT_PRUNE` | não | retenção da auditoria (padrão 90 dias, ou a da organização, 365) e a poda, que só roda com `LUMI_AUDIT_PRUNE=on` |
| `LUMI_MAX_FILE_MB` | não | limite de anexo (padrão 25, de 1 a 1024) |
| `LUMI_FEDERATION_FILE_QUOTA_MB` | não | total de anexos que o servidor aceita receber por vínculo de federação (padrão `10240`; `0` não recebe nenhum) |
| `LUMI_FEDERATION_FILE_MBPS` | não | taxa máxima de envio de anexos pela federação, em MiB/s (padrão `32`) |
| `LUMI_FILE_SCAN_CMD` | não | antivírus dos anexos recebidos por federação: caminho absoluto de um executável. Veja `server/docs/FILES.md` |
| `LUMI_LOG_FORMAT`, `LUMI_LOG_LEVEL` | não | `json` (padrão) e `info` |
| `LUMI_METRICS_ADDR` | não | liga o `/metrics` (Prometheus); desligado se vazio. Veja a [seção 10](#10-monitoramento) |
| `LUMI_TOKEN_EXCHANGE`, `LUMI_DEVICE_VERIFICATION_URI` | não | troca de token para backends confiáveis (`on` liga; veja o [guia da organização](./ORGANIZACAO.md#12-troca-de-token-para-um-backend-confiável)) e a página de aprovação do device flow |

Guarde as variáveis em um arquivo `.env` com modo `0600`, fora do git, e a chave em um
arquivo próprio (`secrets/lumi_secret_key`, `0400`).

### 5. Primeiro boot e o admin inicial

1. Gere os segredos: `openssl rand -hex 32` para `LUMI_DB_PASSWORD` e `openssl rand
   -base64 32 > secrets/lumi_secret_key`.
2. Defina `LUMI_ADMIN_USERNAME` e `LUMI_ADMIN_PASSWORD` **juntos** (o servidor recusa só
   um dos dois). Eles só têm efeito enquanto a tabela de usuários está vazia.
3. Suba: `docker compose -f deploy/compose.org.yaml up -d --build`. O `migrate` roda
   antes do servidor.
4. Confira: `curl -fsS https://lumi-api.empresa.example/readyz` devolve `{"status":"ok"}`
   e `docker compose -f deploy/compose.org.yaml exec server /lumi-server status` mostra a
   versão do esquema e as migrações pendentes.
5. Entre na web com o admin, troque a senha e **apague `LUMI_ADMIN_USERNAME` e
   `LUMI_ADMIN_PASSWORD`** do `.env`; suba de novo (`up -d`). O admin do primeiro boot já
   é administrador do servidor (`server_admin`, para o painel).
6. Crie um segundo administrador (`lumi-server admin grant <usuário>`): as regras de
   segurança do SSO exigem pelo menos duas pessoas com acesso.
7. Todo o resto é por convite (`LUMI_REGISTRATION=invite-only`). Um servidor com a
   senha de administração perdida se recupera pelo terminal: `lumi-server user password
   <usuário>`.

### 6. Criar a organização

Opcional; veja [Comece sem organização e sem SSO](#comece-sem-organização-e-sem-sso).

```sh
docker compose -f deploy/compose.org.yaml exec server /lumi-server org create \
  --name "Empresa" --slug empresa --owner <admin> [--owner <outro>] \
  [--retention-days 365] [--default-role member|guest]
docker compose -f deploy/compose.org.yaml exec server /lumi-server org show
```

Pelo menos um `--owner` (um usuário que já existe) é obrigatório. Daí em diante toda conta
local ativa tem um papel na organização, os grupos, concessões e pastas restritas passam a
valer, e a retenção da auditoria passa a ser a da organização. Grupos, concessões e
pastas se gerenciam pelo painel e pela API de administração (`docs/SPEC-ENTERPRISE.md`
seções 3 a 8 e 15).

### 7. SSO (OIDC e GitHub)

SSO não precisa de organização, mas precisa de `LUMI_SECRET_KEY` (sem ela, salvar um
provedor responde `409 secret_key_missing`). Os provedores são configurados no **painel de
administração** (ou pela API de administração), por um administrador que confirma a senha;
não há variável por provedor.

1. No IdP (Entra, Google, Keycloak, Authentik, GitHub ou outro OIDC), crie um cliente
   confidencial e copie o id e o segredo.
2. No painel, crie o provedor com esses dados. Ele nasce **desligado**. O painel mostra
   então o endereço de retorno,
   `<LUMI_PUBLIC_BASE_URL>/api/auth/sso/<id do provedor>/callback`: cadastre-o no IdP. O
   `<id>` só existe depois de salvar. Teste a conexão, ligue o provedor e entre com uma
   conta de teste: só a primeira entrada prova que o id e o segredo estão certos.

   Pela API, o mesmo passo (de uma máquina que alcance a rede do compose; a API de
   administração não tem porta publicada):
   ```sh
   # função auxiliar: roda o curl numa rede do compose (o nome é <projeto>_lumi)
   c() { docker run --rm -i --network lumi-org_lumi curlimages/curl -fsS \
         -H 'Content-Type: application/json' "$@"; }
   # sessão de administrador (lps_, 12 h); copie o campo "token" da resposta
   c -d '{"username":"<admin>","password":"<senha>"}' http://server:8081/admin/v1/session
   LPS=lps_…
   c -H "Authorization: Bearer $LPS" -d '{"password":"<senha>"}' \
     http://server:8081/admin/v1/step-up                     # vale 5 min
   c -H "Authorization: Bearer $LPS" http://server:8081/admin/v1/providers -d '{
       "slug":"empresa-sso","display_name":"Entrar com a Empresa","kind":"oidc",
       "issuer":"https://idp.empresa.example/realms/empresa",
       "client_id":"…","client_secret":"…","enabled":false,
       "config":{"vendor":"keycloak","allowed_email_domains":["empresa.example"],
                 "jit":true,"default_org_role":"member"}}'
   ```
   Depois de cadastrar o endereço de retorno no IdP, ligue com `PATCH
   /admin/v1/providers/<id>` e `{"enabled":true}`. Os campos de `config` e as regras (por exemplo, `jit: true` exige uma restrição como
   `hosted_domain`, `allowed_tenants`, `allowed_orgs` ou `allowed_email_domains`, senão
   `422 jit_needs_restriction`) estão em `docs/SPEC-ENTERPRISE.md` seção 9.1, e as
   particularidades de Entra, Google e Keycloak na 9.6.
3. IdP em rede privada: ponha o CIDR dele em `LUMI_SSO_ALLOWED_CIDRS`; caso contrário a
   descoberta e a JWKS são recusadas (só https e só endereços públicos).
4. Teste com uma conta de teste antes de mudar qualquer política. `GET
   /api/auth/sso/providers` lista os provedores ativos para as telas de login.
5. **Política de senha** (`lumi-server policy show`, `policy set password_login
   enabled|admin_only|disabled`): só tire de `enabled` depois de dois administradores
   terem identidade vinculada a um provedor ativo; o servidor recusa antes disso. O
   caminho de emergência fica no terminal do host: `lumi-server policy set password_login
   enabled`, `lumi-server user password <usuário>` e `lumi-server user mfa-reset
   <usuário>`.
6. Rotação da chave dos segredos: defina a nova `LUMI_SECRET_KEY`, ponha a antiga em
   `LUMI_SECRET_KEY_PREVIOUS`, reinicie, rode `lumi-server secrets rotate`, remova a
   antiga.

### 8. Backups diários e o ensaio de restauração

Um backup completo tem **três** partes. Falta uma, a restauração é parcial.

| Parte | Como | Por quê |
|---|---|---|
| Postgres | `pg_dump -Fc` | contas, papéis, auditoria, estado Yjs, provedores |
| Diretório das vaults (`LUMI_ROOT`) | `tar` do volume `vaults` | os markdown são a fonte da verdade |
| Chave `LUMI_SECRET_KEY` | cópia do arquivo, **guardada em outro lugar** (cofre de segredos da empresa), nunca junto do dump | sem ela os segredos dos provedores e as sementes TOTP do dump não abrem; junto do dump, quem roubar o backup abre tudo |

Backup (um `cron` diário no host; o `backup` do `compose.prod.yaml`, com perfil `ops`, faz
as duas primeiras partes e guarda os 7 últimos):

```sh
cd <checkout> && F=deploy/compose.org.yaml
docker compose -f $F --profile ops run --rm backup     # db-AAAAMMDD-HHMMSS.dump + vaults-….tar.gz
# copie o volume `backups` para fora do host (outro disco, outro site, versionado)
```

Mantenha cópias fora do host que guarda os dados e teste a leitura delas. Os dumps contêm
dados pessoais: cifre-os em repouso e aplique a mesma retenção que a política de LGPD da
empresa (o apagamento de um usuário **não** apaga o que já está em backup; decida e
documente o prazo).

**Antes de restaurar a produção:** avise as pessoas para abrirem o lumi com conexão e esperarem
"atualizado", ou exportarem o que ainda não foi enviado. Um aparelho com texto pendente numa nota
que não existe no backup recebe "não encontrada" e apaga a cópia local dela.

**Ensaio de restauração** (a cada trimestre e depois de toda mudança de versão
principal), num projeto separado, sem tocar na produção:

```sh
F=deploy/compose.org.yaml
docker compose -p lumi-drill -f $F up -d postgres
docker compose -p lumi-drill -f $F --profile ops run --rm --entrypoint sh backup -c \
  'pg_restore -h postgres -U lumi -d lumi --clean --if-exists /backups/db-AAAAMMDD-HHMMSS.dump'
docker run --rm -v lumi-drill_vaults:/vaults -v lumi-drill_backups:/backups:ro alpine:3.24.4 \
  sh -c 'tar -C /vaults -xzf /backups/vaults-AAAAMMDD-HHMMSS.tar.gz'
# suba o servidor com a chave guardada à parte e confira:
docker compose -p lumi-drill -f $F up -d server
docker compose -p lumi-drill -f $F exec server /lumi-server status
docker compose -p lumi-drill -f $F exec server /lumi-server user list
# entre num livro de teste, abra uma nota e, se houver SSO, o login pelo provedor
docker compose -p lumi-drill -f $F down -v        # apague o ensaio
```

Registre a data, o dump usado e quanto tempo levou. Um backup que nunca foi restaurado
não é um backup. (O restore do volume `backups` para o projeto de ensaio exige copiar os
arquivos para `lumi-drill_backups`; os nomes dos volumes seguem o nome do projeto.)

### 9. Federação entre dois sites

Dois servidores lumi (por exemplo, a matriz e uma filial) podem compartilhar livros. Cada
livro tem um servidor de origem; o outro lado mantém uma réplica ou um espelho somente
leitura (`docs/SPEC-ESPELHO-SELADO.md`).

1. Cada lado tem `LUMI_PUBLIC_BASE_URL` com a sua URL pública **https**: é a identidade
   dele. `GET /api/federation/identity` devolve o nome e a chave pública para conferir.
2. Os dois lados precisam se alcançar por https. A federação recusa, por padrão,
   endereços privados e http (proteção contra SSRF). Entre sites ligados por rede privada
   ou VPN, liste a sub-rede do outro em `LUMI_FEDERATION_ALLOWED_CIDRS` (por exemplo
   `10.20.0.0/16`), de cada lado. `LUMI_FEDERATION_ALLOW_HTTP` existe só para
   desenvolvimento; não use em produção.
3. Quem entra em livros remotos é um usuário listado em `LUMI_FEDERATION_OPERATORS`
   (padrão: o admin do primeiro boot).
4. Na origem, quem tem a capacidade `vault.federate` cria o convite:
   `POST /api/vaults/<livro>/federation-invites` (corpo `{"mode":"mirror"}` para um
   espelho; sem `mode`, uma réplica). No outro servidor, o operador entra com `POST /api/federation/join
   {"home_url","token","mode"?}`.
5. Acompanhe e controle pelo terminal: `lumi-server federation list|status <id>|pause
   <id>|resume <id>|revoke <id>`. Revogar é imediato; o que o espelho faz com a cópia
   depois (`keep` ou `purge`) é definido no convite.
6. Com a organização, servidores parceiros podem ser aprovados uma vez, comparando as
   impressões digitais da chave por outro canal (`docs/SPEC-ENTERPRISE.md` seção 14); sem
   isso, o vínculo exige o operador.
7. Não abra a federação só para o proxy: o endpoint `/api/federation/*` e o WebSocket de
   retransmissão passam pela mesma API pública.

### 10. Monitoramento

- Vivacidade e prontidão: `GET /healthz` (o processo responde) e `GET /readyz` (o
  banco responde, `503` caso contrário). Aponte a verificação do proxy e do monitor externo
  para elas, via `https://lumi-api…`.
- `lumi-server status [--json]` (dentro do contêiner): versão, esquema e migrações
  pendentes, usuários, sessões, conexões, latência do banco. Os mesmos números estão na
  API de administração (`GET /admin/v1/status`).
- Métricas Prometheus: opcionais. `LUMI_METRICS_ADDR=127.0.0.1:9090` liga o `/metrics`
  (federação, espelhos e leitura pública; `server/docs/ADMIN.md`). A rota **não tem
  autenticação**: mantenha em loopback e colete com um agente que divida a rede do
  contêiner do servidor (`network_mode: service:server`), nunca publique a porta.
  `LUMI_METRICS_VAULT_LABELS=true` acrescenta um rótulo por livro; deixe desligado, se não
  precisar, para o id dos livros não sair do processo.
- Alertas que valem a pena: `readyz` falhando por mais de 1 minuto; disco do volume das
  vaults e do Postgres acima de 80 %; falha do backup do dia (ou arquivo mais novo com
  mais de 26 h); certificado do proxy a menos de 14 dias de vencer; `lumi_mirror_*` com
  atraso crescente, se usar espelhos; picos de `admin.login_failed` na auditoria.
- Logs: JSON em stdout (`docker compose logs server`), com rotação no driver
  `json-file`. Códigos, tokens e senhas não são registrados.

### 11. Atualizações por versão fixada, com backup antes

Nunca atualize por `main`. A cada versão:

1. Leia as notas da versão (GitHub/Gitea) e a seção de migrações. Sem exceção, faça o
   [backup](#8-backups-diários-e-o-ensaio-de-restauração) **antes** e confirme que o
   arquivo existe.
2. Troque a versão fixada e reconstrua:
   ```sh
   git fetch --tags && git checkout vX.Y.Z && git submodule update --init --recursive
   docker compose -f deploy/compose.org.yaml build --pull
   docker compose -f deploy/compose.org.yaml up -d      # o migrate roda antes do servidor
   ```
3. Confira `readyz`, `lumi-server version` e `lumi-server status` (esquema sem migração
   pendente), e abra um livro e uma nota. Servidor e clientes têm que ser de versões que
   as notas dizem ser compatíveis; atualize os clientes (apps, TUI) junto.
4. **Reverter**: as migrações não voltam sozinhas. Se a versão nova aplicou uma migração
   incompatível, pare o servidor, restaure o dump anterior (ensaio da seção 8), faça o
   checkout da versão antiga e suba de novo. Por isso o backup vem antes.

### 12. Comece sem organização e sem SSO

O caminho mais curto para um piloto:

1. Suba só o necessário: Postgres, servidor, web e proxy; sem `LUMI_SECRET_KEY`, sem
   organização, sem provedor, sem painel. Contas por convite, senha local.
2. Um servidor assim se comporta exatamente como um lumi sem recursos de empresa
   (`docs/SPEC-ENTERPRISE.md` seção 2): nenhum campo novo nas respostas.
3. Depois, **em qualquer ordem e sem migrar nada**:
   - o painel (`admin`) e a API de administração (`LUMI_ADMIN_ADDR`);
   - uma `LUMI_SECRET_KEY` (guarde-a já no cofre; entra no backup);
   - SSO ([seção 7](#7-sso-oidc-e-github)); contas existentes se vinculam pelo e-mail
     confirmado com a senha, ou o administrador as vincula antes;
   - MFA (`LUMI_MFA_POLICY`, precisa da chave);
   - a organização ([seção 6](#6-criar-a-organização)): as contas já existentes ganham
     um papel (`member`, ou o `--default-role`), os livros existentes viram `standard`;
   - federação ([seção 9](#9-federação-entre-dois-sites)).
4. Cada passo é pelo terminal ou pela API de administração e fica na auditoria.

Itens que este guia não cobre: alta disponibilidade (o servidor é um processo único com
um Postgres), SAML (reservado na spec, ainda não existe) e a troca de token para backends
(veja `ORGANIZACAO.md`, passo 12, e `docs/INTEGRATION.md`).
