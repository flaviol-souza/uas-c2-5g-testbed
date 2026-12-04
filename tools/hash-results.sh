#!/usr/bin/env bash
# hash-results.sh — grava results/SHA256SUMS com o SHA-256 de todos os CSV/TXT de results/.
# Rode ao fim de cada medição e copie os hashes dos arquivos citados para o logbook.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../results"
find . -type f \( -name '*.csv' -o -name '*.txt' \) ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS
echo "results/SHA256SUMS: $(wc -l < SHA256SUMS) arquivos"
