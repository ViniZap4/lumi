# Backlog

Coisas para fazer depois, sem ordem fixa de execução. Cada item vira spec em `docs/` antes de virar código, como nas outras ondas.

Atualizado em 2026-12-15. O acompanhamento detalhado, com status por issue, está no livro `~/lumi/lumi-projeto` (projetos v2, chave `LUMI`).

## Pendências pequenas

- **Idioma do terminal em Mac com sistema em inglês.**
  - O `lumi` lê `LANG`/`LC_ALL`, que no Mac do dono são `en_US.UTF-8`. Por isso o Automático abre sempre em inglês, mesmo quando a pessoa quer português.
  - Opções:
    - no macOS, ler também `AppleLanguages`, como o app faz;
    - ou só documentar `language: pt-BR` no `config.yaml`.
  - Adiado por decisão do dono.
- **Rótulos que diferem entre os clientes** (achados na conferência das docs do site, 2026-12-06):
  - sair da conta: o Mac diz "Sign out" / "Sign out on this Mac (app + Terminal)", e a web diz "Sign out of this device";
  - "Pendente": a web usa "Pending", o Mac usa "pending", e nenhum dos dois tem a forma com contagem que o site cita ("Pending N");
  - o site cita o onboarding "How do you like to write?" (Vim / Standard keyboard / Teach me), que não existe em nenhum catálogo.
- **Teste do Mac falhando antes das mudanças de 2026-12-06:** `DatesRenderTests` "card detail with recurrence and reminder".
- **`books.yaml` sobrescrito pelo Mac** (bug, 2026-12-06): o app regravou o arquivo com a lista que tinha na memória e apagou um livro que o terminal tinha adicionado. **Resolvido** (apple e7f9151, tui 3108ca3): ler, alterar e gravar sob a mesma trava do terminal, e reler quando o arquivo muda.
- **Quadro do Mac não rola até o item em foco** (bug, 2026-12-06): mover o foco com hjkl para um card ou coluna fora da tela não rola. **Resolvido** (apple e763e9b).
- **Abrir arquivo `.md` solto no Mac:** hoje o terminal abre `lumi <pasta>` e `lumi arquivo.md`, e o Mac só abre pastas ("Abrir pasta…"). Falta "Abrir arquivo…", registrar o app como editor de `.md` ("Abrir com" no Finder) e `lumi open <caminho>`. Esperando o dono confirmar.
- **Projetos v2, ajustes:** `project.set` não aceita `scope: all`; ligar a visão geral não cria a nota dela; `card.promote` ainda cria issue v1; medir o custo do índice de issues (60 escritas de agente levaram mais de 5 s no runner).
- **Tamanho da web:** `shell.js` com 180,4 KB, acima da linha de aviso de 180 KB; o portão de tamanho pede aprovação do dono para `run` e `api`.

## Navegação e interface (pedidos de 2026-12-06)

Pedidos do dono depois de testar no Mac. Valem para os três clientes, então mexem no mapa de teclas (SPEC-KEYMAP) e precisam de spec antes do código.

- **Voltar e avançar:** histórico de navegação para sair de uma issue em tela cheia, de um link aberto, de um canvas e de qualquer outra tela, como a lista de saltos do vim (`Ctrl-o` / `Ctrl-i`) e `⌘[` / `⌘]` no Mac.
- **Lista e Quadro na mesma aba:** uma só visão de issues com troca do tipo de exibição (lista, quadro), em vez de abas separadas.
- **Modo de dicas `f` em tudo:** links, abas, botões, cards e controles, como as extensões Vimium dos navegadores.
- **Painel flutuante:** abrir um card ou issue num painel com bordas arredondadas, flutuando à direita ou à esquerda, sem sair do quadro.
- **Várias janelas independentes:** uma janela nova não deve repetir tudo da atual; abrir uma nota numa janela nova.
- **Ícone próprio por tipo de item:** nota, projeto, issue, canvas, kanban, planilha, slides e pasta, com uma tabela única de tipo para ícone (glifo no terminal), usada no explorador, nas abas, na Início, na paleta e na troca de livros.
- **Tirar o menu de troca de livros** (pedido de 2026-12-07): o menu que abre no chip do livro (lista de livros por conta, "New book", "Link a book from a server", "Accounts and servers") sai. A troca de livro passa a ser a Início, que já lista os livros; a Início ganha os comandos New book, Link a book e Accounts and servers (teclas e paleta). Vale para web, Mac e terminal; `gb` e o clique no chip passam a levar à Início, e `[`/`]` continuam trocando de livro direto. Spec pronta em 2026-12-10: SPEC-PARTE2 §2 e §2.1 (teclas `a`, `u`, `s` na Início), §2.2 (nível de acesso, selo de somente leitura e grupos, LUMI-165), §4.1 (ciclo de vida do cartão, LUMI-179); SPEC-KEYMAP e vetores `keymap` e `hover`.

**Andamento (2026-12-15):** navegação de projetos N1 e N2 (painel como janela) entregues na v0.4.8. Seguimentos: N3 a N5.

**Andamento (2026-12-07):** SPEC-NAVEGACAO implementada na web, no Mac e no terminal (voltar/avançar, Lista e Quadro numa aba, dicas `f`, painel flutuante, janelas independentes no Mac, ícones por tipo, Abrir arquivo no Mac). Lacunas: Mac (painel do card no Kanban, ajuste do painel lateral, ManageBooksSheet, ícones na busca) e terminal (painel lateral, dicas fora da tela de projetos, `Space h` no editor, ícones). Tags nas issues: web e terminal feitos, Mac pendente.

## Livros entre local e servidor

Especificação: [`docs/SPEC-LIVROS-SERVIDORES.md`](./SPEC-LIVROS-SERVIDORES.md) (ligar com envio em lote, políticas, pessoas, tirar do servidor, multi-servidor, ondas L0–L5, decisões abertas).

**Andamento (2026-12-06):** L0 feita no servidor (`POST /api/vaults/:vault/import`, `max_file_mb` em `/api/info`). L1 feita no terminal (`lumi books link --create/--into/--resume`). O Mac já lê e grava os campos novos do `books.yaml` (`placement`, `disclosure`). Falta:
- L0: o campo `invited_by` nos membros e os filtros do audit;
- L1: lotes em paralelo e evitar a cópia de conflito no primeiro sync depois de "manter os dois";
- L2 feita: Mac ("Ligar a um servidor…", aba Pessoas, tela "Livros e servidores"), web (aba Pessoas, tela de livros; sem ligar, decisão 8). L1 com lotes em paralelo e regra do "manter os dois" (§2.5) no terminal e no Mac.
- L3 a L5; convite por nome de usuário (falta a rota no servidor).

**Gerenciar onde um livro mora.** Hoje um livro local não sobe para o servidor:
- o Mac não tem a opção;
- `lumi books link` só liga a um livro que já existe no servidor;
- `lumi vault sync` pula notas que o servidor não conhece.

A ideia é um painel único por livro, no Mac, na web e no terminal, para decidir onde ele está e quem acessa. A SPEC-LIVROS §"Ligar" é o ponto de partida, mas é preciso escrever uma spec nova antes do código.

- **Levar um livro local para um servidor ("Ligar a um servidor…"):**
  - escolher a conta e criar o livro no servidor (ou escolher um que já existe e mesclar);
  - enviar todas as notas e anexos, preservando frontmatter, datas, pastas e `.canvas`;
  - mostrar progresso, permitir retomar se cair e fazer um relatório no fim;
  - a pasta local nunca é apagada: ela passa a ser a cópia ligada;
  - no terminal: `lumi books link <pasta> --server <url> --create`.
- **Automático ou perguntando:**
  - **Ajuste por conta:** "Novos livros locais: perguntar / subir automaticamente para <servidor> / manter só locais".
  - **Ajuste por livro:** "Sempre local" ou "Sincronizar com…".
  - **Notas novas criadas fora do app** (pasta ligada, editor externo): o padrão é enviar sozinho, com opção de perguntar antes.
  - Sempre mostrar o que vai sair do aparelho antes da primeira subida (LGPD).
- **Pessoas e acesso, pelo próprio app:**
  - membros, convites por link ou usuário, e papéis (Admin, Editor, Viewer, Commenter e papéis próprios);
  - níveis de acesso por livro e, talvez no futuro, por pasta;
  - ver quem tem acesso e desde quando, trocar o papel e remover;
  - um histórico de quem mudou o quê (o `audit` do servidor).
- **Tirar do servidor:**
  - **"Desligar"** (já existe): o servidor fica intacto e a pasta vira um livro local.
  - **"Tirar do servidor e manter local":** primeiro baixa tudo, depois apaga no servidor, com confirmação dupla e `vault.manage`. Os outros membros são avisados.
  - **"Transferir a posse"** para outra pessoa antes de sair.
- **Mais de um servidor:**
  - o mesmo livro sincronizado em dois servidores, por federação ou por espelho de mão única, com um servidor "casa";
  - mudar a casa do livro de um servidor para outro (migrar), mantendo o histórico do CRDT (`crdt_epoch`);
  - um painel que mostra, por livro, em quais servidores ele está, o estado de cada um e o último envio.
- **Visão geral:** uma tela "Livros e servidores" que lista cada livro com onde ele está (local, servidor A, B), quem acessa e o estado. As ações acima ficam num menu por livro.

## Configurações

Especificação: [`docs/SPEC-SETTINGS.md`](./SPEC-SETTINGS.md) (registro, escopos, arquivo compartilhado, ondas S0–S4, decisões abertas).

**Andamento (2026-12-06):** S0 e S1 feitas nos três clientes: registro, vetores, `~/.config/lumi/settings.yaml` compartilhado entre o app e o terminal, com escrita dupla no `config.yaml`/`apple.yaml`, e `lumi.v2.settings` na web. Os padrões do terminal agora seguem o registro (tema `auto`, claro `tokyo-day`, escape de 200 ms); o Mac mantém os padrões antigos de quem atualiza. Falta:
- o Mac não vê na hora uma mudança que o terminal faz no `settings.yaml`, só na próxima leitura;
- S2 feita nos três clientes (tela única, busca, `:settings <id>`, paleta, desfazer, restaurar padrão; teclas `settings` cobradas em todos).
- S3 e S4.

**Melhorar o sistema de configurações em todos os clientes** (web, Mac e TUI).

- **A mesma estrutura em todos:**
  - as mesmas seções, nomes e ordem: Geral, Aparência, Editor, Teclado, Livros, Contas e servidores, IA, Sincronização, Privacidade e Sobre;
  - um registro único das configurações em `spec/`, com id, tipo, padrão, valores e texto pt-BR/en;
  - os clientes geram ou validam a partir dele, com vetores de paridade.
- **Fácil de achar:**
  - busca em todos os clientes;
  - cada opção com uma linha explicando o que faz;
  - um link direto por id (`:settings editor.vim`, `lumi://settings/...`);
  - todas as opções também na paleta.
- **Pelo teclado:**
  - `j`/`k` entre opções, `h`/`l` ou `Enter` para mudar, `/` para buscar;
  - `u` desfaz a última mudança;
  - a legenda na parte de baixo mostra as teclas.
- **Mudanças:**
  - toda mudança vale na hora, sem botão "Salvar";
  - um indicador marca o que difere do padrão;
  - "Restaurar padrão" por opção e por seção.
- **Níveis:**
  - o que vale **neste aparelho**, o que vale **na minha conta** (sincroniza entre aparelhos pelo servidor) e o que vale **neste livro** (configurações do livro);
  - a tela mostra de onde vem cada valor.
- **Exportar e importar** as configurações (YAML), e um perfil inicial na primeira execução (vim ou não, tema, idioma).
- **Consistência entre os clientes:**
  - os arquivos `config.yaml` (TUI), `apple.yaml` (Mac) e as configurações da web usam as mesmas chaves;
  - se possível, um arquivo de configurações compartilhado no Mac entre app e TUI, como já acontece com `books.yaml`.
- **Organização:** juntar coisas que hoje estão espalhadas, como IA, tokens de agente, calendário ICS, temas, `.vimrc`, Reduzir movimento e idioma.

## Projetos v2

**Andamento (2026-12-07):** P0.1 (spec), P1.1 (servidor e terminal) e P2.1 (web) feitas; a P3.1 (Mac) fica pendente, depende do porte dos planejadores para Swift. O livro `lumi-projeto` foi migrado para pastas por data (`Issues/2026/12/`).

**Andamento (2026-12-06):** P0 (spec, planners, vetores), P1 (servidor: índice, executor, `project.migrate`; terminal: comandos `issue`/`project`/`cycle`/`release`/`roadmap`), P2 (web: Lista, Quadro, Árvore, filtro, captura rápida, visão geral) e o núcleo da P3 no Mac (Lista, Quadro, Árvore, filtro, captura, cabeçalho da issue) feitos. Falta: tela interativa no terminal, Roadmap e Relatórios (web e Mac), o resto da P3 e a P4 (limpeza do v1). O livro `~/lumi/lumi-projeto` já usa o modelo 2, com um projeto por componente e a visão geral. A emenda 8db2e9b da spec adiciona issues em `Issues/AAAA/MM/`, regras de projeto e `issue.adopt`/`issue.release`/`issue.relocate` (registro 1.8.0), com as ondas P0.1 a P3.1 por fazer nos clientes.

Pedido do dono (2026-12-06): o sistema de projetos está confuso e pouco intuitivo.

- **Mais minimalista e explícito:** menos conceitos, menos abas (de seis para quatro visões: Lista, Quadro, Árvore, Roadmap).
- **Backlog dentro do projeto:** controle e gestão do backlog na própria tela, com ordem por `rank`, sem quadros guardados.
- **Issue em mais de um projeto:** uma issue vive uma vez e aparece em vários projetos (por exemplo "Configurações S3" em web, Apple, TUI e servidor).
- **Visão geral opcional:** um projeto que mostra todos os outros, que "pode ser habilitado" por livro.
- **Hierarquia:** pai e filho (épico, feature, tarefa).
- **Tipos de issue:** feature, bug, chore e outros, num registro pequeno configurável por livro.
- **O próprio lumi como projetos:** um projeto por componente (servidor/API, web, admin, TUI, Apple/macOS, spec, site) mais um geral.
- **Decisões de 2026-12-06 (v2.1, `docs/SPEC-PROJECTS-V2.md`):** (1) escala para 10 anos e ~50 mil issues: pastas `Issues/AAAA/MM/` por data de criação (caminho fixo, "arquivada" é filtro), `Issues/`, `Ciclos/` e `Releases/` ocultas no explorador, índice local persistente por cliente e `issue.relocate` para os livros existentes; (2) regras opcionais por projeto (modelo, campos padrão, padrão de pasta; argumentos explícitos sempre vencem); (3) qualquer nota vira issue (`issue.adopt`) e volta a nota (`issue.release`, chave aposentada). Ondas P0.1 spec, P1.1 servidor/TUI, P2.1 web, P3.1 Mac.
- **Spec:** `docs/SPEC-PROJECTS-V2.md`, revisada (concorrência no frontmatter, migração sem quebrar links, referências por wikilink, rank determinístico). Decisões adotadas como padrão no fim: formato do arquivo, layout de pastas e armazenamento do rank.

## Portal de admin

Spec: `docs/SPEC-ADMIN.md`.

**Andamento (2026-12-06):** A0 feita (pt-BR/en, os 12 temas, trilho, estados vazio/erro/carregando). A1 feita (teclado `admin.*` com vetores, legenda, `?`, paleta, dicas, confirmação em linha). Ainda não foi conferido num navegador. Falta:
- checar o contraste nos 12 temas;
- seletor de idioma na tela de login;
- A2 feita (ações de federação, cliente nas sessões, selos de espelho).
- A3 a A5.

**Melhorar o painel de administração** (`web-client/admin`, SvelteKit BFF, `/admin/v1`) em três frentes: mais gestão, design novo e teclado vim.

- **Mais gestão e controle:**
  - **Usuários:**
    - criar, desativar, desbloquear e resetar a senha;
    - forçar a saída de todas as sessões;
    - ver os aparelhos e as sessões ativas;
    - ver o último acesso;
    - dar ou tirar `server_admin`, pelo painel e não só pelo CLI.
  - **Livros:**
    - lista com tamanho, número de notas, membros e última atividade;
    - política de IA;
    - publicação (`/p/<slug>`);
    - transferir a posse;
    - arquivar ou excluir, com confirmação dupla.
  - **Convites:** criar, ver quem usou e revogar; limite de usos e validade.
  - **Federação e espelhos:**
    - servidores ligados e o estado de cada um;
    - `mirror status/resync/pause/resume`, que hoje só existem no CLI;
    - alertas de `erasure_lagging`.
  - **IA:**
    - tokens de agente de todos os usuários e as aprovações pendentes;
    - consumo por agente;
    - revogar em massa.
  - **Auditoria:** busca e filtros no `audit` (por usuário, livro, ação e período) e exportação em CSV.
  - **Saúde do servidor:**
    - disco, Postgres e tamanho do estado Yjs;
    - conexões WS e feed SSE;
    - backups (último, tamanho e restaurar);
    - versão e migrações aplicadas.
  - **Limites e políticas:**
    - cadastro aberto ou por convite;
    - `LUMI_MAX_FILE_MB`;
    - limites de conexão;
    - tempo de sessão.
    - Ajustáveis pelo painel quando for seguro; o resto fica só leitura, mostrando o valor do env.
  - **LGPD:** exportar os dados de um usuário, apagar a conta com tudo o que é dela, e um registro dos pedidos.
- **Design:**
  - adotar a linguagem visual dos apps (`DESIGN-LANGUAGE.md`): temas, tipografia, molas, ponto de status "vivo", listas escalonadas;
  - um painel inicial com números e gráficos simples (usuários ativos, livros, uso de disco, sincronizações);
  - tabelas densas e legíveis, com estados vazios e de erro bem feitos;
  - funcionar no celular.
  - Também adotar o i18n (pt-BR/en), como no web.
- **Vim motion e teclado:**
  - o mesmo mapa de teclas dos apps (`SPEC-KEYMAP.md`):
    - `j`/`k` nas listas, `gg`/`G`, `/` para filtrar com `n`/`N`, `Enter` para abrir, `Esc` para voltar;
    - `Espaço Espaço` para a paleta, `f` para o modo de dicas, `?` para a ajuda;
  - atalhos de ação seguindo o explorador: `d` desativar/excluir com confirmação em linha, `r` renomear;
  - legenda de teclas embaixo, como nos apps;
  - ações perigosas nunca rodam só pelo teclado sem confirmação.
  - Entram vetores de teclado para o admin em `spec/vectors/keymap`.

## Livros com git

**Livros que são repositórios git, com commit e push automáticos.**

Spec: `docs/SPEC-GIT.md`.

- **Compatibilidade com `.git`:**
  - reconhecer um livro que já é um repositório: mostrar a branch, o remoto e o estado (limpo, alterado, à frente/atrás);
  - ignorar `.git/` e respeitar o `.gitignore` em explorador, busca, sync e anexos;
  - nunca enviar `.git/` ao servidor;
  - histórico de uma nota a partir do `git log` (ver versões e restaurar uma versão como uma nova edição);
  - funcionar em livros locais e ligados, no Mac, no TUI e no servidor (a pasta do livro no disco).
- **Auto commit e push configuráveis:**
  - **Quando:** a cada N minutos de inatividade, ao fechar a nota ou o livro, num horário fixo, ou manual (`:commit`, palavra-chave na paleta).
  - **Mensagem por modelo:**
    - título: `{autor}: {data}` ou `{nota} — {data}`;
    - descrição: lista de arquivos criados, alterados e apagados, e a contagem de linhas;
    - placeholders no padrão de `SPEC-TEMPLATES` (`{{date}}`, `{{author}}`, `{{files}}`…);
    - conventional commits opcional.
  - **Push:** automático ou só commit; escolher o remoto e a branch; pull com rebase antes do push.
  - **Filtros:** pastas ou padrões fora do auto commit; anexos grandes avisam (ou usam Git LFS se configurado).
  - **Credenciais:** usar o git e o SSH do sistema; nunca guardar senha no livro.
  - **Configuração por livro:** em "Configurações do livro → Git", com padrão por aparelho.
- **Sem conflito com o servidor e com várias pessoas ao mesmo tempo:**
  - **Um só escritor git por livro.** Quando o livro está ligado a um servidor, quem faz commit é o **servidor** (o espelho em disco, que já é a fonte da verdade e já junta as edições ao vivo de todo mundo pelo CRDT), ou um aparelho eleito. Nunca vários aparelhos commitando a mesma pasta.
    - Um "líder de commit" por livro, guardado no servidor.
  - **Os commits nascem do estado já mesclado pelo CRDT,** nunca do texto de um cliente só. Assim um commit nunca briga com uma edição ao vivo: ele só fotografa o disco num momento estável, com debounce e uma janela sem escrita.
  - **Autoria:** o servidor sabe quem editou cada trecho (origins por usuário e `op:*`/`ai:*`) e pode colocar `Co-authored-by` dos editores do período, ou um commit por pessoa, conforme configurado.
  - **Mudanças que chegam pelo git** (pull, outro clone, edição externa) entram pelo mesmo caminho do `fswatch`: diff mínimo para o CRDT, sem replace-all, sem quebrar quem está editando. Conflito de merge no git vira uma cópia "(conflito git)", como o "(conflito offline)" de hoje, e nunca marcadores `<<<<<<<` dentro da nota.
  - **Livro local sem servidor:** o próprio cliente commita, com lock para não rodar dois commits ao mesmo tempo (app e TUI no mesmo Mac).
- **Segurança e LGPD:**
  - avisar antes do primeiro push que o conteúdo vai para o remoto;
  - nunca commitar `.lumi/` com tokens ou segredos;
  - livros selados nunca fazem push em texto claro.

## Leitura

**Leitura assistida e animada.** É inspirada no projeto Focus, mas deve ser melhor do que ele.

- **Focus:** o app web em https://focus-vz.vercel.app (código: `github.com/ViniZap4/focus-web`). Aproveitamos os quatro modos, a rampa de velocidade, a ênfase biônica, a pausa em pontuação e a voz com plano B por temporizador; melhoramos com ponto de fixação (ORP), pausas por tipo de bloco e tempo restante real.
- **Spec:** `docs/SPEC-LEITURA.md` (modelo puro com vetores, teclas no contexto `reading`, acessibilidade, voz, IA opcional, ondas R0 a R3).
- **Andamento (2026-12-06):** R0 feita (modelo e vetores no `spec/`, ajustes `appearance.reading.*`, teclas `reading`; modo Paced na web com `Espaço v r` / `:ler`, atrás do ajuste oculto `appearance.reading.enabled`). Falta R1 a R3 e Mac/terminal.

Ideias iniciais:

- **Modo leitura focada:**
  - destaca a frase ou o parágrafo atual e esmaece o resto;
  - o texto avança no ritmo da pessoa, com rolagem guiada.
- **Leitura palavra a palavra (RSVP):**
  - ponto de fixação marcado;
  - velocidade ajustável (ppm);
  - pausa automática em pontuação, títulos e blocos de código.
- **Efeitos visuais:**
  - transições com as molas de `DESIGN-LANGUAGE.md`;
  - barra de progresso e tempo restante;
  - tudo desligado em Reduzir movimento.
- **Leitura assistida:**
  - voz (TTS) com o trecho lido destacado;
  - resumo ou explicação de um trecho pela IA opcional, seguindo a `SPEC-AI`.
- **Clientes:** web, Mac e TUI. O TUI pode ter um modo RSVP simples.

## Apresentação

**Sistema de apresentação dinâmica.** A ideia é uma nota virar slides.

- **Formato em markdown puro:** `---` ou títulos separam os slides, e o frontmatter define `lumi-view: slides`. Deve ser compatível com o Advanced Slides/Marp do Obsidian sempre que possível.
- **Recursos:**
  - transições animadas entre slides (elementos compartilhados, molas);
  - modo apresentador com notas e um cronômetro;
  - navegação pelo teclado com `j`/`k`, `h`/`l` e `Espaço`;
  - tela cheia.
- **Conteúdo vivo:** os blocos de kanban, canvas, gráficos e planilhas entram nos slides.
- **Exportação:** PDF ou HTML estático, talvez pelo espelho de publicação.
- **Spec:** `docs/SPEC-SLIDES.md`.

## Planilhas

- **Formato:** uma planilha dinâmica guardada como texto que o git consegue ler.
  - Pode ser `.csv` com um sidecar de fórmulas, ou markdown com tabela e um bloco de fórmulas. O formato ainda precisa ser decidido em spec.
- **Fórmulas e referências:**
  - fórmulas com recálculo ao vivo;
  - referências entre células e entre notas.
- **Edição:**
  - edição ao vivo pelo CRDT, com edições mínimas como no resto (`lumi-ops/1`);
  - mesmo teclado vim das tabelas GFM: `Tab`/`Enter`, ordenar e filtrar.
- **CSV:** abrir, editar e salvar `.csv` diretamente, preservando o arquivo no disco. Também importar e exportar.
- **Tabela dinâmica:** agrupar, somar, contar e filtrar.
- **Spec:** `docs/SPEC-SHEETS.md` (formato recomendado: nota markdown com tabela GFM e bloco `lumi-formulas`; decisões abertas no fim).

## Gráficos

**Criador de gráficos.**

- **Fontes de dados:** planilhas, CSV, tabelas GFM, consultas de projeto (velocidade, burndown) e a agenda.
- **Tipos:** barras, linhas, área, pizza/rosca e dispersão.
- **Formato:** um bloco em markdown (`chart`) que aponta para os dados.
- **Edição:** um editor visual que escreve esse bloco.
- **Visual:** o mesmo da linguagem de design, com animação de entrada e temas.
- **Clientes:** web e Mac. O TUI mostra o gráfico em caracteres (sparklines e barras).
- **Spec:** `docs/SPEC-CHARTS.md`.

## Lançamento: site, instalação e downloads

Pedido de 2026-12-07. Épico LUMI-146 no livro do projeto, com as sub-issues abaixo.

- **Release nova com a build mais recente:** DMG universal, binários do terminal e `SHA256SUMS.txt`, no GitHub e no Gitea.
- **Instalador de uma linha para o terminal:** `curl -fsSL …/install.sh | sh` em macOS e Linux (Debian/Ubuntu, Arch, openSUSE, Fedora), e `irm …/install.ps1 | iex` no Windows. Detecta sistema e arquitetura, baixa da release, confere o SHA256, instala em `~/.local/bin` (ou `%LOCALAPPDATA%`) sem sudo e avisa do PATH.
- **Pacotes nativos:** Homebrew tap, AUR, `.deb`/`.rpm` (nfpm ou goreleaser), Scoop e winget.
- **Imagens Docker públicas** do servidor e da web no GHCR (grátis para imagens públicas), multi-arquitetura, com um `compose.yaml` de exemplo para auto-hospedar.
- **Página de downloads:** comando de instalação por sistema, DMG, Docker e link para a doc de instalação do servidor.
- **Landing:** versões e recursos atuais, e correção dos problemas.
- **READMEs** de todos os repositórios: instalação, recursos e links.

## Empresas: organização, grupos, acesso, SSO e federação

Pedido de 2026-12-07: o lumi deve servir bem a empresas com vários times, tanto para projetos quanto para leitura, e o portal de admin deve dar controle total. Épico LUMI-154 no livro do projeto.

- **Spec primeiro** (LUMI-155): organização, grupos aninhados, papéis por nível, tipos de livro e herança de acesso; revisão com Opus antes do código.
- **Login por SSO com OIDC** (LUMI-156): Microsoft Entra ID, Google, Keycloak, Authentik e GitHub, vários provedores por servidor (como Gitea e Portainer), vínculo com conta existente, login no terminal por device flow. A senha local continua como opção do admin.
- **Provisionamento** (LUMI-157): conta criada no primeiro login, grupos do provedor mapeados para grupos do lumi, SCIM depois.
- **Segundo fator e passkeys** (LUMI-158): TOTP e WebAuthn, exigíveis por política.
- **Grupos e hierarquia** (LUMI-159): organização, times e subtimes, dono do grupo, papéis herdados.
- **Livros pessoais, de grupo e da organização** (LUMI-160): acesso concedido a grupos, somente leitura para quem precisar.
- **Permissão por pasta e pastas restritas** (LUMI-161), junto com os livros selados (LUMI-10).
- **Federação v2** (LUMI-162): confiança entre servidores por organização, mapeamento de grupos, revogação e auditoria por vínculo.
- **Portal de admin com controle total** (LUMI-163): usuários, grupos, livros, matriz de acesso, SSO, federação, sessões e políticas.
- **Auditoria e LGPD** (LUMI-164): exportação e retenção de logs, exportação e exclusão de dados por usuário, relatórios de acesso.
- **Clientes** (LUMI-165): nível de acesso visível, selo de somente leitura, livros por grupo na Início.

**Andamento (2026-12-15):** entregues e no ar (v0.4.6 a v0.4.8):
- E1 organização, grupos e concessões; E2 SSO e device flow; E3 páginas de admin; E4 MFA (TOTP e códigos de recuperação); E7 retenção e histórico da auditoria;
- E8 os clientes: selo de acesso, livros de grupo, botões de SSO, ajustes de MFA e cadeado de pasta restrita;
- E5 pastas restritas (LUMI-161, migração 0026); a revisão achou e corrigiu 2 vazamentos.

**Próximos, em ordem:**
1. LUMI-342 troca de token para backends confiáveis (rascunho em `docs/drafts/SPEC-ENTERPRISE-token-exchange.md`, esperando a revisão do dono), LUMI-343 aprovação de dispositivo no Mac e URI de verificação configurável, LUMI-344 `LUMI_SECRET_KEY` em produção (o dono cria o segredo);
2. E6 federação v2 (LUMI-162);
3. em paralelo: LUMI-345 links externos nas issues e LUMI-346 OpenAPI do admin;
4. depois: LUMI-347, 348 e 349.

**Seguimentos:** LUMI-351, 352 e 353.

**Decisões do dono ainda abertas:**
- `LUMI_AUDIT_PRUNE` ligado ou desligado;
- `LUMI_SECRET_KEY`;
- as 3 decisões da spec de formatos;
- D1 a D3 do rascunho de troca de token.

## Pedidos de 2026-12-07 (tarde)

Detalhe e status no livro do projeto.

- **Cartão de prévia (hover), épico LUMI-175:** não fecha ao clicar no link e fica na tela nova; às vezes aparecem dois (o antigo continua); continua aberto ao rolar. Primeiro as regras do ciclo de vida na spec (um só por janela; fecha ao navegar, rolar, digitar, Esc e ao sair do link e do cartão), depois visual e ações novos (tipo e ícone, propriedades, abrir, abrir ao lado, copiar link, fixar; atraso e tamanho configuráveis).
- **Modelo de issue (épico LUMI-142):** issue simples (só título) fica inline na nota do pai ou do backlog raiz e vira nota própria quando cresce; uma issue pode ter várias notas de apoio; issue com filhas mostra um Quadro delas na própria nota; subprojetos com progresso somado. Precisa de emenda na SPEC-PROJECTS-V2 e revisão Opus.
- **Prévias no explorador:** projeto com resumo vivo (status, progresso, ciclo, próximas issues, bugs), Visão geral com um cartão por projeto, issue/ciclo/release com propriedades em vez do markdown cru.
- **Projetos:** coluna Backlog recolhida esconde até o resultado da busca (bug p1); pastas de issues com granularidade por livro (`issues.shard: day|month|year`) e `relocate --from any`; ciclos (sprints) sem tela de planejamento, sem gestão de ciclos na interface e sem burndown.
- **Leitura:** links relativos dentro de tabela (texto em código, destino pasta) não abrem.
