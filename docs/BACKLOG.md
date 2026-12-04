# Backlog

Coisas para fazer depois, sem ordem fixa de execução. Cada item vira spec em `docs/` antes de virar código, como nas outras ondas.

Atualizado em 2026-12-04, depois da v0.2.0.

## Pendências pequenas

- **Idioma do terminal em Mac com sistema em inglês.**
  - O `lumi` lê `LANG`/`LC_ALL`, que no Mac do dono são `en_US.UTF-8`. Por isso o Automático abre sempre em inglês, mesmo quando a pessoa quer português.
  - Opções:
    - no macOS, ler também `AppleLanguages`, como o app faz;
    - ou só documentar `language: pt-BR` no `config.yaml`.
  - Adiado por decisão do dono.
- **IA do Mac responde sempre em pt-BR**, mesmo com a interface em inglês. O prompt deveria seguir o idioma escolhido.
- **Docs do site:** os rótulos em inglês foram escritos antes do catálogo do app existir. É preciso conferir se batem com o texto real.
- **TUI:** o nome do livro aparece duas vezes, no chip e na linha de status.
- **IA do Mac com Apple Intelligence não lê a nota aberta.**
  - **Como reproduzir:**
    1. Abrir o livro Exemplos, na nota "Comece aqui".
    2. Abrir a conversa (`gA`), com o provedor Apple Intelligence.
    3. Pedir "consegue resumir".
  - **O que acontece:**
    - o modelo chama `note.read` com o id `"abrir"`, que ele inventou;
    - a chamada falha com "Nota não encontrada";
    - a resposta final é "Não foi possível encontrar a nota 'abrir'".
  - **Causa provável:** o modelo pequeno da Apple não recebe ou não usa o id da nota atual.
  - **Correção sugerida:**
    - quando a conversa é sobre uma nota, mandar o texto da nota já no contexto inicial;
    - num `note.read` com id desconhecido, resolver por título ou cair na nota atual;
    - ao falhar, tentar de novo uma vez com o id certo.
  - **Mistura de idiomas no cabeçalho:** ele mostra "AI · … Apple Intelligence (on this Mac)" em inglês, enquanto a resposta vem em português. Ver também o item da IA que responde sempre em pt-BR.

## Livros entre local e servidor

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

## Portal de admin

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

## Leitura

**Leitura assistida e animada.** É inspirada no projeto Focus, mas deve ser melhor do que ele.

> A definir: o link e o que exatamente se quer aproveitar do Focus.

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

## Gráficos

**Criador de gráficos.**

- **Fontes de dados:** planilhas, CSV, tabelas GFM, consultas de projeto (velocidade, burndown) e a agenda.
- **Tipos:** barras, linhas, área, pizza/rosca e dispersão.
- **Formato:** um bloco em markdown (`chart`) que aponta para os dados.
- **Edição:** um editor visual que escreve esse bloco.
- **Visual:** o mesmo da linguagem de design, com animação de entrada e temas.
- **Clientes:** web e Mac. O TUI mostra o gráfico em caracteres (sparklines e barras).
