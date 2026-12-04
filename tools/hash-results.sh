#!/usr/bin/env bash
# hash-results.sh <run> — gera o manifesto de uma execução de medição.
#
# Entrada : results/<run>/   (CSVs brutos e pcaps: FORA do git)
# Saída   : data/manifests/<run>/SHA256SUMS   (hash de cada arquivo bruto)
#           data/manifests/<run>/*.txt         (resumos e metadados pequenos, copiados)
# Os manifestos entram no git; os dados brutos vão para uma GitHub Release (docs/DATA.md).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?uso: hash-results.sh <run>   (pasta dentro de results/)}"
SRC="$ROOT/results/$RUN"
DST="$ROOT/data/manifests/$RUN"
[ -d "$SRC" ] || { echo "não existe: $SRC" >&2; exit 1; }

mkdir -p "$DST"
(cd "$SRC" && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum) > "$DST/SHA256SUMS"
# resumos/metadados pequenos (< 64 KiB) viajam com o git
(cd "$SRC" && find . -maxdepth 1 -type f -name '*.txt' -size -64k -exec cp {} "$DST/" \;)
echo "$DST/SHA256SUMS: $(wc -l < "$DST/SHA256SUMS") arquivos"
