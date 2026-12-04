#!/usr/bin/env bash
# m3-repeat.sh <i_inicio> <i_fim> [prefixo] — repete o teste de degrau do M3, uma SESSÃO por execução.
#
# Sessão = stack derrubado com --purge e subido de novo (contêineres, redes, MongoDB, sessões PDU e
# processo do PX4 novos). Um boot novo do host é outra coisa: este script não reinicia o host.
# Para execuções em boots diferentes, rode-o uma vez por boot (o boot_id vai para os metadados).
#
# Uso: tools/m3-repeat.sh 1 5                 # cria results/m3_rep_<data>_1 .. _5
#      tools/m3-aggregate.py results/m3_rep_<data>_*
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
I0="${1:?uso: m3-repeat.sh <i_inicio> <i_fim> [prefixo]}"
I1="${2:?uso: m3-repeat.sh <i_inicio> <i_fim> [prefixo]}"
PFX="${3:-m3_rep_$(date +%Y-%m-%d)}"

"$ROOT/tools/run-meta.sh" --check-ac
for i in $(seq "$I0" "$I1"); do
  RUN="${PFX}_$i"
  echo "########## execução $i ($RUN): nova sessão"
  RUN_NAME="${RUN}_down_antes" "$ROOT/compose/down.sh" --purge >/dev/null 2>&1 || true
  "$ROOT/compose/up.sh" >/dev/null 2>&1
  # espera o PX4 subir (o servidor da sonda roda no namespace do drone)
  for _ in $(seq 1 120); do
    docker logs drone 2>&1 | grep -q "Startup script returned successfully" && break
    sleep 1
  done
  sleep 10
  mkdir -p "$ROOT/results/$RUN"
  echo "boot_id=$(cat /proc/sys/kernel/random/boot_id)" > "$ROOT/results/$RUN/session.txt"
  echo "session_index=$i" >> "$ROOT/results/$RUN/session.txt"
  RC=0
  "$ROOT/tools/m3-step.sh" "$RUN" || RC=$?
  echo "rc=$RC" >> "$ROOT/results/$RUN/session.txt"
  echo "execução $i: rc=$RC"
done
RUN_NAME="${PFX}_down_final" "$ROOT/compose/down.sh" >/dev/null 2>&1 || true
