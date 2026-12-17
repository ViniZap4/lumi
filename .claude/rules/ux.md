---
paths:
  - "web-client/**"
  - "tui-client/**"
  - "apple-client/**"
  - "spec/vectors/keymap/**"
  - "docs/SPEC-KEYMAP.md"
  - "docs/SPEC-PARTE2.md"
  - "docs/SPEC-NAVEGACAO*.md"
  - "docs/DESIGN-LANGUAGE.md"
---

# UX model (all clients)

The clients are keyboard-first but mouse-friendly, with the same keymap everywhere (contract: `docs/SPEC-PARTE2.md`). Changing a key in one client means changing it in all of them.
- **Navigation is the floating explorer, and only that** (owner decision, 2026-11-24): there is no full-screen explorer or books sidebar.
  - Opening a book restores the saved split layout, else the last opened note, else a calm home with the explorer auto-opened.
  - Open the explorer with `-`, `<leader>e`, `:explore`, the toolbar button or the palette. A book chip at the top of the shell shows the open book; `gb`, a click on it or `h` at the explorer's book root drop the book switcher under it (filter, books grouped by account; a top sheet on narrow screens); `[`/`]` cycle books.
  - Narrow screens get a full-height sheet.
- **Explorer:** `j/k/h/l`, `gg/G`, counts, `/` filter with `n/N`, `a` new (`dir/name` creates folders, `name.canvas` creates a canvas), `r` rename/move, `d` delete with an inline confirm, `y/p` duplicate. `Enter` opens here; `Ctrl-v`/`Ctrl-s` open in a split.
- **Notes:** Reading | Live | Source, plus the split preview beside Source. Kanban notes (Obsidian format) open as a Board and `.canvas` files (JSON Canvas 1.0) as a Canvas; both are registered note views with a Source switch.
- **Splits:** `Ctrl-w v/s/q/o/=`, `:vsplit`/`:split [note]`, and `Ctrl-h/j/k/l` plus `Ctrl-w` to move between panes.
- **Links:** `gf`/`Enter` follow; `Ctrl-w f` and `⌘`/Ctrl-click open in a vsplit, `Ctrl-w F` in an hsplit.
- **Hover card:** after 350 ms over a link, or with `K`.
- **App keys:** `space`/⌘K palette, `space ;` lumi's command line (`:` is vim only), `?` help, `f`/`F` hint mode, `,` settings (`:settings` in the editor; ⌘, in the Mac app only). A one-line command legend sits above the status line.
- **Motion "the app feels alive":**
  - spring motion, shared-element transitions, staggered lists;
  - a breathing/pulsing sync dot and a remote-edit flash.
  - It never blocks input, stays ≤220 ms on the typing path, and turns off entirely under Reduce Motion (system or app setting).
- **CLI:** `lumi open [book[/note]]` opens the Mac app via `lumi://open?...` (strictly validated; it never adds accounts or books), or the web deep link `#/b/<vault>/n/<note>` elsewhere.

