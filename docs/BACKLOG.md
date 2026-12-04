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
