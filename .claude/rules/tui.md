---
paths:
  - "tui-client/**"
---

# TUI (`tui-client/`, Go + Bubbletea)

Submodule `ViniZap4/lumi-tui`.

## Build & run
```bash
cd tui-client
go build -o lumi . && ./lumi                # book picker / explorer
./lumi login <server-url>                   # sign in (accounts keyed by server+username)
./lumi accounts [--verify] | ./lumi vaults | ./lumi vault link|clone|unlink|sync|manage ...
go test ./... && go vet ./...
go test ./ui -update                        # regenerate golden renders in ui/testdata/golden
```
Tests must never touch the real `~/.config/lumi`: `ui/main_test.go` points HOME/XDG at a temp dir.

## Layout
- `main.go` dispatches the CLI subcommands; `cmd_*.go` hold the handlers.
- `account/`, `books/`, `feed/`: accounts, books.yaml, SSE, lineage.
- `ui/`: Bubbletea explorer with Miller columns, glamour/chroma prose preview, legend, palette and mouse; goldens in `ui/testdata/golden/`.
- `theme/` has the same 12 themes as the web.
- `i18n/`: pt-BR and English copy (typed keys, `def` pt/en pairs per area in `msg_*.go`, CLDR pt/en plurals, `dates.go` for month/weekday names and relative times). Language: `--lang` > config `language: auto|pt-BR|en` (Ajustes → Geral → Idioma / Language, live) > `LUMI_LANG`/`LC_ALL`/`LC_MESSAGES`/`LANG`. `--json` and piped output never change. Tests pin pt-BR (`LUMI_LANG=pt-BR` in TestMain; English goldens use `withLang`); `ui/i18n_lint_test.go` flags new hard-coded pt-BR literals (allowlist `ui/testdata/i18n-allow.txt`).

