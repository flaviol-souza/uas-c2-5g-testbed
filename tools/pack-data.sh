#!/usr/bin/env bash
# pack-data.sh <run> <tag> — packs results/<run>/ to attach to a GitHub Release.
#
# Generates results/_release/<tag>.tar.gz (+ .sha256) and prints the `gh release create` command.
# It publishes nothing: the release is created by an authenticated person.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${1:?usage: pack-data.sh <run> <tag>}"
TAG="${2:?usage: pack-data.sh <run> <tag>   (e.g. data-m2-baseline)}"
SRC="$ROOT/results/$RUN"
[ -d "$SRC" ] || { echo "does not exist: $SRC" >&2; exit 1; }
[ -f "$ROOT/data/manifests/$RUN/SHA256SUMS" ] || { echo "run first: tools/hash-results.sh $RUN" >&2; exit 1; }

OUT="$ROOT/results/_release"
mkdir -p "$OUT"
tar -C "$ROOT/results" -czf "$OUT/$TAG.tar.gz" "$RUN"
(cd "$OUT" && sha256sum "$TAG.tar.gz" > "$TAG.tar.gz.sha256")
echo "Package: $OUT/$TAG.tar.gz ($(du -h "$OUT/$TAG.tar.gz" | cut -f1))"
echo "SHA-256: $(cut -d' ' -f1 "$OUT/$TAG.tar.gz.sha256")  (record in the logbook)"
echo
echo "After pushing the commit, publish (a person with an authenticated gh):"
echo "  gh release create $TAG --title '$TAG' \\"
echo "     --notes 'Raw data of $RUN. Manifest: data/manifests/$RUN/SHA256SUMS' \\"
echo "     '$OUT/$TAG.tar.gz' '$OUT/$TAG.tar.gz.sha256'"
