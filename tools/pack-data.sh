#!/usr/bin/env bash
# pack-data.sh <run> <tag> — empacota results/<run>/ para anexar a uma GitHub Release.
#
# Gera results/_release/<tag>.tar.gz (+ .sha256) e imprime o comando `gh release create`.
# Não publica nada: a criação da release é feita por uma pessoa autenticada.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?uso: pack-data.sh <run> <tag>}"
TAG="${2:?uso: pack-data.sh <run> <tag>   (ex.: data-m2-baseline)}"
SRC="$ROOT/results/$RUN"
[ -d "$SRC" ] || { echo "não existe: $SRC" >&2; exit 1; }
[ -f "$ROOT/data/manifests/$RUN/SHA256SUMS" ] || { echo "rode antes: tools/hash-results.sh $RUN" >&2; exit 1; }

OUT="$ROOT/results/_release"
mkdir -p "$OUT"
tar -C "$ROOT/results" -czf "$OUT/$TAG.tar.gz" "$RUN"
(cd "$OUT" && sha256sum "$TAG.tar.gz" > "$TAG.tar.gz.sha256")
echo "Pacote : $OUT/$TAG.tar.gz ($(du -h "$OUT/$TAG.tar.gz" | cut -f1))"
echo "SHA-256: $(cut -d' ' -f1 "$OUT/$TAG.tar.gz.sha256")  (registre no logbook)"
echo
echo "Depois do push do commit, publique (uma pessoa com gh autenticado):"
echo "  gh release create $TAG --title '$TAG' \\"
echo "     --notes 'Dados brutos de $RUN. Manifesto: data/manifests/$RUN/SHA256SUMS' \\"
echo "     '$OUT/$TAG.tar.gz' '$OUT/$TAG.tar.gz.sha256'"
