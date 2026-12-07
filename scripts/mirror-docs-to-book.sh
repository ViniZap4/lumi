#!/bin/sh
# Mirrors the normative docs of this repo into the project book (owner
# decision 2026-12-07: the repo stays the source; the book keeps a copy).
# Usage: scripts/mirror-docs-to-book.sh [book-dir]   (default ~/lumi/lumi-projeto)
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
book=${1:-"$HOME/lumi/lumi-projeto"}
dst="$book/Documentação/Specs"
briefs="$book/Documentação/Briefs"
mkdir -p "$dst" "$briefs"
rev=$(git -C "$repo" rev-parse --short HEAD)
copy() { # $1 source, $2 dest
  { printf '> Cópia de `%s` (lumi %s). A fonte é o repositório; edite lá.\n\n' "${1#"$repo"/}" "$rev"; cat "$1"; } > "$2"
}
for f in "$repo"/SPEC.md "$repo"/docs/*.md; do
  n=$(basename "$f" .md)
  [ "$n" = BACKLOG ] && continue
  copy "$f" "$dst/$n.md"
done
for f in "$repo"/docs/briefs/*.md; do copy "$f" "$briefs/Brief $(basename "$f")"; done
{
  printf '# Specs\n\nCópias das specs normativas do repositório lumi (%s). A fonte é o repositório.\n\n' "$rev"
  for f in "$dst"/*.md; do n=$(basename "$f" .md); [ "$n" = Specs ] || printf -- '- [[%s]]\n' "$n"; done
} > "$dst/Specs.md"
echo "mirrored $(ls "$dst" | wc -l | tr -d ' ') specs and $(ls "$briefs" | wc -l | tr -d ' ') briefs at $rev"
