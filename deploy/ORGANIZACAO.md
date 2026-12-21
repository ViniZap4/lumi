# Guia do servidor de uma organização (lumi v0.5.0)

Para a equipe de TI que vai subir o lumi para a sua organização. Este guia é a ordem dos
passos e as decisões de cada um. O **como** detalhado (compose, proxy, variáveis, backup,
federação, monitoramento) está na seção "Servidor de uma organização" do
[`deploy/README.md`](./README.md); as rotas e os formatos da API de administração estão em
[`server/docs/ADMIN.md`](../server/docs/ADMIN.md); os contratos, em
[`docs/SPEC-ENTERPRISE.md`](../docs/SPEC-ENTERPRISE.md). Nada aqui repete esses arquivos: onde
houver comando longo, o passo aponta para a seção.

Cada camada é opcional e se liga depois, sem migrar nada. Um servidor sem organização, sem
SSO e sem webhooks se comporta como um lumi comum. Para um piloto, faça os passos 1 a 3, pule
para o 14 e volte aos outros quando precisar.

## Ordem dos passos

1. Requisitos
2. Segredos (incluindo `LUMI_SECRET_KEY`)
3. Subir o servidor e o primeiro administrador
4. A organização
5. Grupos e concessões
6. SSO (OIDC)
7. Política de MFA
8. Device flow (terminal)
9. Pastas restritas
10. Auditoria e LGPD
11. Webhooks para os seus sistemas
12. Troca de token para um backend confiável
13. Federação com outro servidor
14. Backups e restauração
15. Atualizações
16. Lista de verificação para entrar em produção

## 1. Requisitos

- Um host Linux com Docker e o plugin Compose, 2 vCPU e 2 GB de RAM para começar. O servidor
  é um processo único com um Postgres 16: não há alta disponibilidade nesta versão.
- Nomes DNS com certificado: API (`lumi-api.…`), web (`lumi.…`) e, se usar o painel,
  `lumi-admin.…`. O TLS termina num proxy reverso; o servidor não termina TLS.
- Um checkout do repositório guarda-chuva numa **versão fixada** (`vX.Y.Z`), com os
  submódulos. O servidor usa cgo, então a imagem é construída aqui (`server/Dockerfile`).
- Para SSO: um IdP OIDC com cliente confidencial. Para webhooks e troca de token: nada a
  mais além do que está abaixo.
- Passo a passo do compose e do proxy: `deploy/README.md`, seções 1 a 3 de "Servidor de uma
  organização".

## 2. Segredos

| Segredo | Como gerar | Onde guardar |
|---|---|---|
| `LUMI_DB_PASSWORD` | `openssl rand -hex 32` | `.env` com modo `0600`, fora do git |
| `LUMI_SECRET_KEY` | `openssl rand -base64 32` (32 bytes em base64) | arquivo `secrets/lumi_secret_key` (`0400`) usado por `LUMI_SECRET_KEY_FILE`, **e uma cópia no cofre de segredos da empresa** |
| Senha do primeiro admin (`LUMI_ADMIN_PASSWORD`) | gerador de senhas | só no primeiro boot; depois apague |

### `LUMI_SECRET_KEY`

- Defina **só uma** de `LUMI_SECRET_KEY` ou `LUMI_SECRET_KEY_FILE` (as duas juntas são erro).
  Prefira o arquivo.
- O que ela sela, com AES-256-GCM: os segredos dos provedores SSO, as sementes do segundo
  fator (TOTP), os segredos de assinatura e as URLs das assinaturas de webhook. A chave
  nunca vai para o banco.
- **Faça a cópia de segurança antes de qualquer outra coisa e guarde-a longe do dump do
  Postgres.** Junto do dump, quem roubar o backup abre tudo; sem ela, o backup não abre.
- **O que se perde sem a chave:** os segredos dos provedores SSO (será preciso recadastrar
  cada provedor), as sementes TOTP (todo mundo com segundo fator perde o fator; é preciso
  `lumi-server user mfa-reset <usuário>` e novo cadastro) e as assinaturas de webhook (URL e
  segredo ilegíveis; é preciso recriá-las). As notas, as contas e as senhas **não** dependem
  dela.
- Sem a chave, o servidor sobe, mas salvar um provedor, cadastrar TOTP e criar uma assinatura
  de webhook respondem `409 secret_key_missing`, e a política de MFA não é aplicada (o log
  avisa).
- Rotação: ponha a nova em `LUMI_SECRET_KEY`/`LUMI_SECRET_KEY_FILE` e a antiga em
  `LUMI_SECRET_KEY_PREVIOUS`, reinicie, rode `lumi-server secrets rotate`, confira e remova a
  antiga. Guarde a antiga até confirmar o backup seguinte. Ver `deploy/README.md`, seção 7,
  item 6.

## 3. Subir o servidor e o primeiro administrador

1. Monte o `compose.org.yaml` e o proxy como em `deploy/README.md` (seções 2 e 3). Só o proxy
   publica portas. Nunca publique `LUMI_ADMIN_ADDR` (8081) nem `LUMI_METRICS_ADDR`.
2. Defina `LUMI_ADMIN_USERNAME` e `LUMI_ADMIN_PASSWORD` juntos. Só valem com a tabela de
   usuários vazia.
3. Suba, confira `GET /readyz` e `lumi-server status` (seção 5 do README).
4. Entre, troque a senha e **apague as duas variáveis** do `.env`; suba de novo. Esse usuário
   já é `server_admin` (painel e API de administração).
5. Crie um **segundo** administrador: `lumi-server admin grant <usuário>`. As regras de
   segurança do SSO e do último administrador exigem pelo menos duas pessoas.
6. Deixe `LUMI_REGISTRATION=invite-only` (padrão). Quem entra, entra por convite ou por SSO.
7. O painel é opcional. A API de administração (`/admin/v1`) é o que o painel usa; o contrato
   estável está em `server/docs/openapi/admin-v1.yaml` e a política em `ADMIN.md` ("Estabilidade
   e contrato OpenAPI").

Recuperação no terminal do host, sem o painel: `lumi-server user password <usuário>`,
`lumi-server user mfa-reset <usuário>`, `lumi-server policy set password_login enabled`.

## 4. A organização

Uma organização por servidor, opcional.

```sh
docker compose -f deploy/compose.org.yaml exec server /lumi-server org create \
  --name "Empresa" --slug empresa --owner <admin> [--owner <outro>] \
  [--retention-days 365] [--default-role member|guest]
docker compose -f deploy/compose.org.yaml exec server /lumi-server org show
```

- Escolha pelo menos dois donos (`--owner`), pessoas diferentes.
- Toda conta local ativa ganha um papel (`member` ou o `--default-role`); os livros existentes
  viram `standard`.
- `--retention-days` (30 a 3650) vira a retenção da auditoria (passo 10).
- Papéis da organização: `owner`, `admin`, `member`, `guest`. Mudar o papel é
  `PATCH /admin/v1/org/members/{id}`; rebaixar o último dono é recusado (`last_org_owner`).
- Contrato: SPEC-ENTERPRISE seções 3 a 5; rotas: `ADMIN.md`, "Organização, grupos e acesso".

## 5. Grupos e concessões

- Grupos aninhados (até 5 níveis) com papéis `owner`, `maintainer` e `member`:
  `POST /admin/v1/groups`, `PUT /admin/v1/groups/{id}/members/{user}`.
- Tipos de livro: `standard`, `personal`, `group` e `org`. Livros de grupo e da organização são
  a base do acesso por equipe; um livro **pessoal** o administrador só vê como metadados.
- Concessões: um grupo (ou a organização inteira) recebe um papel num livro:
  `PUT /admin/v1/vaults/{id}/grants`. O acesso efetivo de uma pessoa é a união das suas fontes,
  depois os tetos (SPEC-ENTERPRISE seção 6).
- Para ver quem tem acesso a quê: `GET /admin/v1/access/matrix?user=|group=|vault=` (um filtro)
  e `GET /admin/v1/access/history?vault=&at=` para o passado.
- Concessões que dão acesso a quem pede (membros de grupo, concessões, auto-ingresso) exigem
  **uma pessoa** com sessão de administrador (`lps_`) e step-up; um token `lpa_` recebe
  `403 session_required`.
- Mudanças de acesso fecham sockets e mandam `vault.access`/`vault.revoked` em até 5 s.

## 6. SSO (OIDC)

Pré-requisito: `LUMI_SECRET_KEY` (passo 2) e `LUMI_PUBLIC_BASE_URL`. O passo a passo com os
comandos (`POST /admin/v1/session`, `/step-up`, `/providers`) está em `deploy/README.md`,
seção 7. Decisões:

- O endereço de retorno no IdP é `<LUMI_PUBLIC_BASE_URL>/api/auth/sso/<id do provedor>/callback`.
- Restrinja quem entra: `allowed_email_domains`, `hosted_domain`, `allowed_tenants` (Entra) ou
  `allowed_orgs` (GitHub). Provisionamento automático (`jit: true`) exige uma dessas
  restrições (`422 jit_needs_restriction`).
- IdP em rede privada: `LUMI_SSO_ALLOWED_CIDRS`.
- Teste com uma conta de teste antes de mudar a política de senha. Só tire de `enabled` a
  política `password_login` (`lumi-server policy set password_login admin_only|disabled`)
  depois que dois administradores tiverem identidade vinculada a um provedor ativo; o servidor
  recusa antes disso.
- Contas existentes se vinculam pelo e-mail confirmado com a senha, ou o administrador as
  vincula antes.
- SAML não existe nesta versão.

## 7. Política de MFA

- `LUMI_MFA_POLICY` aceita `off`, `optional`, `required` e `required_for_admins`. Precisa de
  `LUMI_SECRET_KEY`.
- Comece com `required_for_admins`, confirme que os administradores têm fator e códigos de
  recuperação guardados, e só então considere `required`.
- Um provedor pode ter `trust_idp_mfa: true` quando o MFA do IdP conta (só OIDC; nunca GitHub).
- Perdeu o fator: `POST /admin/v1/users/{id}/mfa/reset` (com step-up) ou, no terminal do host,
  `lumi-server user mfa-reset <usuário>`. Os dois encerram as sessões da pessoa e deixam um
  aviso.
- Contrato: SPEC-ENTERPRISE seção 13.

## 8. Device flow (terminal)

O TUI e a linha de comando entram por um código aprovado no navegador (SPEC-ENTERPRISE
seção 11), sem digitar a senha no terminal.

- A página de aprovação fica na web: por padrão, a primeira origem de `LUMI_ALLOWED_ORIGINS`
  (ou `LUMI_WEB_BASE_URL`). `LUMI_DEVICE_VERIFICATION_URI` troca a página; só vale no ambiente
  do servidor, precisa ser https (http só para `localhost`), de uma origem listada em
  `LUMI_ALLOWED_ORIGINS`, e um valor inválido impede a partida.
- Com `LUMI_TRUSTED_PROXIES` correto, a tela de aprovação mostra o IP de quem pediu. Diga às
  pessoas para aprovar só um código que elas mesmas pediram.
- Quando a política de senha for `disabled`, o device flow e o SSO são os caminhos de entrada.

## 9. Pastas restritas

Uma pasta restrita esconde as notas de quem não tem nível nela, em todas as rotas. Vale só
em livros de grupo e da organização.

- Quem cria e mantém é o gestor da pasta, pela rota pública `PUT /api/vaults/{vault}/folders`.
  O administrador do servidor pode **criar** uma regra (`PUT /admin/v1/vaults/{id}/folders`,
  com step-up) e acrescentar um gestor quando todos saíram (`POST …/folders/{rule}/managers`),
  mas nunca vê o caminho de uma nota e nunca troca a lista de uma regra.
- Criar uma regra troca os ids das notas abaixo dela por ids opacos; avise as equipes antes.
- Isto é controle de acesso, não sigilo diante do operador do host: quem lê o disco do
  servidor lê os arquivos (SPEC-ENTERPRISE seção 8). Para sigilo diante do operador, use livros
  selados (`docs/SPEC-ESPELHO-SELADO.md`).
- Use apenas clientes desta versão ou mais novos: clientes antigos reconectam num `4410
  access_lost` e copiam num `404`.
- Nada abaixo de uma pasta restrita é entregue por webhook (passo 11).

## 10. Auditoria e LGPD

- **Retenção.** Sem organização, `LUMI_AUDIT_RETENTION_DAYS` (padrão 90). Com organização, o
  valor dela (30 a 3650), alterável por `PUT /admin/v1/policies/audit_retention_days`. A
  limpeza vem **desligada**: só roda com `LUMI_AUDIT_PRUNE=on`. Decida o prazo com o
  encarregado de dados e ligue a poda.
- **Exportação.** `GET /admin/v1/audit/export?format=csv|ndjson` (até 100 000 linhas por
  chamada, uma por minuto por token). O IP sai como hash e sem caminhos de nota. A própria
  exportação é auditada.
- **Quem teve acesso e quando.** `GET /admin/v1/access/history?vault=&at=`.
- **Direitos do titular.** Cada pessoa exporta os próprios dados em `GET /api/users/me/export`
  (com `enterprise.json` quando há organização) e pode se apagar em `DELETE /api/users/me`. O
  administrador apaga uma conta por `DELETE /admin/v1/users/{id}` (a opção
  `delete_owned_vaults=true` decide o destino dos livros dela). O apagamento remove
  participações, grupos, papel e convites e anonimiza as linhas de auditoria e de histórico.
- **O que o apagamento não alcança:** o que já está em backup e em espelhos e réplicas em
  outros servidores. Defina e documente o prazo de vida dos backups (passo 14) e o prazo de
  apagamento em espelhos (`LUMI_MIRROR_ERASURE_SLA`, padrão `24h`).
- Os clientes apagam as réplicas offline quando o acesso é perdido, sem oferecer exportação.
- Versão dos termos e da política de privacidade: `LUMI_TOS_VERSION` e `LUMI_PRIVACY_VERSION`.

## 11. Webhooks para os seus sistemas

Contrato: [`docs/SPEC-EVENTS.md`](../docs/SPEC-EVENTS.md). Guia para quem programa o
receptor: [`docs/INTEGRATION.md`](../docs/INTEGRATION.md), seção 3.6.

- **Ligar:** `LUMI_WEBHOOKS_ENABLED=true`. Precisa de `LUMI_SECRET_KEY`. Desligado, as rotas
  respondem `404`.
- **Destinos internos:** por padrão só https público. Para um receptor na rede da empresa,
  liste o sufixo de host ou o CIDR em `LUMI_WEBHOOK_ALLOW` (só no ambiente; nunca libera
  loopback nem os endereços de metadados de nuvem).
- **Quem cria:** um administrador do livro (capacidade `webhook.manage`) com sessão de usuário
  e step-up. Tokens `lpk_` de agentes nunca criam assinaturas.
- **Segurança do receptor:** verifique a assinatura Standard Webhooks, rejeite relógio fora de
  ±5 minutos, deduplique por `webhook-id`. A carga leva só ids. Pastas restritas nunca são
  entregues.
- **Operação:** `LUMI_WEBHOOK_WORKERS` (padrão 8), `LUMI_EVENTS_RETENTION` (padrão `30d`). O
  administrador vê, pausa, retoma, desliga e apaga assinaturas em `/admin/v1/webhooks` e vê o
  estado em `/admin/v1/webhooks/stats`. Um receptor fora do ar por 5 dias é desligado.
- **LGPD:** o registro de eventos vive 30 dias por padrão e a carga nunca é guardada.

## 12. Troca de token para um backend confiável

Para um sistema interno que já autenticou a pessoa pelo IdP e precisa agir no lumi **como
ela**, por pouco tempo. Contrato: SPEC-ENTERPRISE seção 9.12; guia do integrador:
`docs/INTEGRATION.md`, seção 2.1. Fica desligada, e precisa de duas chaves:

1. Você, operador do host, define `LUMI_TOKEN_EXCHANGE=on` (precisa de `LUMI_PUBLIC_BASE_URL`;
   qualquer outro valor além de `on` e `off` impede a partida).
2. Um administrador do servidor, com step-up, define `exchange_audiences` na configuração do
   provedor OIDC e cria o cliente de troca (`POST /admin/v1/providers/{id}/exchange-clients`)
   com a chave pública do backend (`…/keys`). Só chave pública: o lumi não guarda segredo do
   backend.

Cuidados:
- A sessão da troca vale no máximo o que o token do IdP vale, não renova e não consegue mudar
  senha, MFA, tokens, aprovar dispositivos nem exportar ou apagar dados.
- Contas de administrador do servidor não são trocadas.
- Remover a chave ou desligar o cliente derruba as sessões dele em até 5 s: esse é o botão de
  emergência.
- A troca só alcança quem já entrou pelo SSO ao menos uma vez.

## 13. Federação com outro servidor

Comandos e variáveis (`LUMI_PUBLIC_BASE_URL`, `LUMI_FEDERATION_ALLOWED_CIDRS`,
`LUMI_FEDERATION_OPERATORS`, convites, `lumi-server federation …`): `deploy/README.md`,
seção 9. Com organização, a v2 acrescenta confiança entre servidores (SPEC-ENTERPRISE
seção 14):

- Cada lado lê ao outro, por um canal separado, a impressão digital da chave
  (`GET /admin/v1/trusted-servers` mostra a de `self`). Aprovar o par é
  `POST /admin/v1/trusted-servers` com a impressão digital conferida (`409 fingerprint_mismatch`
  se não bater), com step-up.
- Limite o que o par alcança com `ceiling`, `allowed_subjects` e `expires_at`;
  `trust_level: link_groups` deixa usar grupos do par em concessões e pastas.
- Troca de chave do par: uma rotação assinada pela chave já fixada é aceita; qualquer outra
  fica pendente até um `POST …/repin` seu, depois de nova conferência.
- Revogar (`DELETE /admin/v1/trusted-servers/{id}`) volta os vínculos às regras da v1.
- Acompanhe com `GET /admin/v1/federation/health`.
- Anexos: a partir da v0.5.0, os arquivos citados pelas notas que o par pode ler vão junto
  nos vínculos de réplica e de espelho, se os dois lados estiverem na v0.5.0 ou mais nova.
  - O envio vem ligado em cada vínculo, inclusive nos que já existiam. Para desligar um deles:
    `PATCH /api/vaults/{livro}/federations/{id}` com `{"files": false}`. Desligar não apaga o
    que já foi recebido; os apagamentos feitos na origem continuam valendo.
  - Quem recebe limita o tamanho por arquivo (`LUMI_MAX_FILE_MB`) e o total por vínculo
    (`LUMI_FEDERATION_FILE_QUOTA_MB`, 10 GiB por padrão; `file_quota_mb` no
    `PATCH /admin/v1/trusted-servers/{id}` muda o de um par, e `0` não aceita nenhum).
  - `LUMI_FILE_SCAN_CMD` (opcional) aponta para um antivírus que confere cada arquivo recebido.
  - Arquivos que o seguidor anexa ainda não voltam para a origem.
- Lembre que uma cópia em outro servidor sai do alcance do seu apagamento (passo 10).

## 14. Backups e restauração

Três partes: dump do Postgres, volume das vaults (`LUMI_ROOT`) e a `LUMI_SECRET_KEY`
guardada à parte (passo 2). Falta uma, a restauração é parcial. Comandos e o ensaio de
restauração: `deploy/README.md`, seção 8.

- Backup diário, cópia fora do host, dumps cifrados em repouso e com prazo de vida alinhado à
  LGPD.
- Ensaie a restauração a cada trimestre e depois de toda mudança de versão principal, e
  registre data, dump e duração.
- Depois de restaurar, confira `lumi-server status`, entre num livro e, se houver SSO, o
  login pelo provedor. Se a chave não bater, os provedores e os fatores não abrem (passo 2).

## 15. Atualizações

Versão fixada, nunca `main`. Leia as notas da versão, faça o backup **antes**, troque o tag,
reconstrua e suba (o `migrate` roda antes do servidor), e confira `readyz`, `lumi-server
version` e `status`. As migrações não voltam sozinhas: reverter é restaurar o dump anterior.
Passo a passo: `deploy/README.md`, seção 11. Atualize os clientes junto; as notas dizem quais
versões servem a quais. Mudanças em `/admin/v1` são só aditivas dentro da v1
(`ADMIN.md`, "Estabilidade e contrato OpenAPI").

## 16. Lista de verificação para entrar em produção

Servidor
- [ ] Imagem construída de um tag `vX.Y.Z`; `lumi-server version` confere.
- [ ] `GET /readyz` responde `ok` pelo nome público; `lumi-server status` sem migração pendente.
- [ ] TLS válido no proxy; só 80 e 443 publicados; 8081 e o `/metrics` inalcançáveis de fora.
- [ ] `LUMI_ALLOWED_ORIGINS`, `LUMI_PUBLIC_BASE_URL` e `LUMI_TRUSTED_PROXIES` corretos.
- [ ] `LUMI_ADMIN_USERNAME` e `LUMI_ADMIN_PASSWORD` apagados do ambiente.
- [ ] Pelo menos dois administradores do servidor.

Segredos e acesso
- [ ] `LUMI_SECRET_KEY` em arquivo `0400`, com **cópia no cofre** e testada numa restauração.
- [ ] Organização criada, com dois donos; grupos e concessões revisados na matriz de acesso.
- [ ] SSO testado com uma conta comum; política de senha decidida; saída de emergência pelo
      terminal testada.
- [ ] `LUMI_MFA_POLICY` definida; administradores com fator e códigos de recuperação.
- [ ] Pastas restritas criadas e testadas com uma conta sem acesso.

Dados e conformidade
- [ ] Retenção da auditoria definida e `LUMI_AUDIT_PRUNE=on` decidido.
- [ ] Rotina de exportação da auditoria e fluxo de pedido do titular (exportar e apagar)
      descritos com o encarregado de dados.
- [ ] Backup diário rodando, cópia fora do host, ensaio de restauração feito e registrado.
- [ ] Prazo de vida dos backups documentado.

Integrações (se usar)
- [ ] Webhooks: `LUMI_WEBHOOKS_ENABLED`, `LUMI_WEBHOOK_ALLOW` mínima, receptor verifica
      assinatura e deduplica.
- [ ] Troca de token: `LUMI_TOKEN_EXCHANGE=on` só se houver backend; cliente com
      `allowed_azp` e `required_scope` restritos.
- [ ] Federação: impressões digitais conferidas por outro canal; tetos definidos.

Operação
- [ ] Alertas de `readyz`, disco, backup e certificado (README, seção 10).
- [ ] Quem atualiza, com qual aviso, e quem tem o cofre da chave.
