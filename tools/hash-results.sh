#!/usr/bin/env bash
# hash-results.sh <run> — generates the manifest of a measurement run.
#
# Input  : results/<run>/   (raw CSVs and pcaps: OUTSIDE git)
# Output : data/manifests/<run>/SHA256SUMS   (hash of each raw file)
#          data/manifests/<run>/*.txt         (small summaries and metadata, copied)
# Manifests go into git; raw data goes to a GitHub Release (docs/DATA.md).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?usage: hash-results.sh <run>   (folder inside results/)}"
SRC="$ROOT/results/$RUN"
DST="$ROOT/data/manifests/$RUN"
[ -d "$SRC" ] || { echo "does not exist: $SRC" >&2; exit 1; }

mkdir -p "$DST"
(cd "$SRC" && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum) > "$DST/SHA256SUMS"
# small summaries/metadata (< 64 KiB) travel with git
(cd "$SRC" && find . -maxdepth 1 -type f -name '*.txt' -size -64k -exec cp {} "$DST/" \;)
echo "$DST/SHA256SUMS: $(wc -l < "$DST/SHA256SUMS") files"
