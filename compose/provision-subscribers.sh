#!/usr/bin/env bash
# provision-subscribers.sh — carrega todos os assinantes em compose/subscribers/*.json
# no WebConsole do free5GC via API REST.
#
# Uso: ./provision-subscribers.sh [--wait]
#   --wait  aguarda o WebConsole ficar disponível antes de provisionar (útil logo
#           após `docker compose up -d`; aguarda até WEBUI_TIMEOUT segundos).
#
# Idempotente: se o IMSI já existe, faz PUT; caso contrário, POST.
# Não usa -d @file (política proibida): lê o JSON com Python e posta via urllib.
#
# Para adicionar um drone: copie compose/subscribers/drone-001.json,
# ajuste ueId/permanentKeyValue/opcValue/gpsis e reexecute este script.

set -euo pipefail

WEBUI_URL="${WEBUI_URL:-http://localhost:5000}"
WEBUI_USER="${WEBUI_USER:-admin}"
WEBUI_PASS="${WEBUI_PASS:-free5gc}"
WEBUI_TIMEOUT="${WEBUI_TIMEOUT:-120}"
SUBS_DIR="$(cd "$(dirname "$0")/subscribers" && pwd)"

WAIT=0
for arg in "$@"; do [ "$arg" = "--wait" ] && WAIT=1; done

# ------------------------------------------------------------------
# 1. Aguarda o WebConsole (opcional)
# ------------------------------------------------------------------
if [ "$WAIT" -eq 1 ]; then
  echo "Aguardando WebConsole em $WEBUI_URL (timeout ${WEBUI_TIMEOUT}s)..."
  ELAPSED=0
  until curl -s -o /dev/null -w '%{http_code}' "$WEBUI_URL/" | grep -q '200\|302'; do
    sleep 3; ELAPSED=$((ELAPSED+3))
    [ "$ELAPSED" -ge "$WEBUI_TIMEOUT" ] && { echo "ERRO: WebConsole não respondeu em ${WEBUI_TIMEOUT}s"; exit 1; }
  done
  echo "WebConsole OK (${ELAPSED}s)"
fi

# ------------------------------------------------------------------
# 2. Obtém token JWT
# ------------------------------------------------------------------
TOKEN=$(python3 - <<PYEOF
import urllib.request, json, sys
req = urllib.request.Request(
    "$WEBUI_URL/api/login",
    data=json.dumps({"username": "$WEBUI_USER", "password": "$WEBUI_PASS"}).encode(),
    headers={"Content-Type": "application/json"},
    method="POST",
)
try:
    with urllib.request.urlopen(req) as r:
        d = json.load(r)
        print(d.get("access_token", ""))
except Exception as e:
    print("", file=sys.stderr)
    raise
PYEOF
)
[ -z "$TOKEN" ] && { echo "ERRO: falha ao obter token JWT do WebConsole"; exit 1; }
echo "Token JWT obtido."

# ------------------------------------------------------------------
# 3. Provisiona cada arquivo JSON
# ------------------------------------------------------------------
OK=0; FAIL=0

for f in "$SUBS_DIR"/*.json; do
  [ -f "$f" ] || continue

  # `if` evita que o set -e encerre o script antes de contar a falha.
  if python3 - "$f" "$TOKEN" "$WEBUI_URL" <<'PYEOF'
import sys, json, urllib.request, urllib.error

fpath, token, base_url = sys.argv[1], sys.argv[2], sys.argv[3]
with open(fpath) as fh:
    sub = json.load(fh)

ue_id  = sub["ueId"]          # e.g. imsi-208930000000001
plmn   = sub["plmnID"]        # e.g. 20893
hdrs   = {"Content-Type": "application/json", "Token": token}
body   = json.dumps(sub).encode()

# Verifica se já existe
chk = urllib.request.Request(f"{base_url}/api/subscriber/{ue_id}/{plmn}",
                              headers=hdrs, method="GET")
try:
    urllib.request.urlopen(chk)
    exists = True
except urllib.error.HTTPError as e:
    if e.code != 404:   # 404 = ainda não existe; qualquer outro código é erro
        print(f"FAIL  GET   {ue_id}  ({fpath})  HTTP {e.code}")
        sys.exit(1)
    exists = False

method = "PUT" if exists else "POST"
url    = f"{base_url}/api/subscriber/{ue_id}/{plmn}"
req    = urllib.request.Request(url, data=body, headers=hdrs, method=method)
try:
    with urllib.request.urlopen(req) as r:
        status = r.status
except urllib.error.HTTPError as e:
    status = e.code

ok = status in (200, 201, 204)
print(f"{'OK' if ok else 'FAIL'}  {method:4s}  {ue_id}  ({fpath})  HTTP {status}")
sys.exit(0 if ok else 1)
PYEOF
  then OK=$((OK+1)); else FAIL=$((FAIL+1)); fi
done

echo ""
echo "Provisionamento concluído: ${OK} OK, ${FAIL} falhas."
[ "$FAIL" -eq 0 ] || exit 1
