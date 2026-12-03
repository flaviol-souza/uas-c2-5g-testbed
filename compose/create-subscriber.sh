#!/usr/bin/env bash
# create-subscriber.sh — cadastra o assinante drone-1 no WebConsole do free5GC.
# Parâmetros lidos de variáveis de ambiente ou padrão (iguais ao uecfg.yaml do compose).
# Requer: WebConsole rodando em WEBUI_URL (padrão http://localhost:5000).
# Idempotente: se o IMSI já existe, faz PUT (atualiza); se não, faz POST.
set -euo pipefail

WEBUI_URL="${WEBUI_URL:-http://localhost:5000}"
WEBUI_USER="${WEBUI_USER:-admin}"
WEBUI_PASS="${WEBUI_PASS:-free5gc}"

# Parâmetros do assinante — altere aqui para novos drones
SUPI="${SUPI:-imsi-208930000000001}"
PLMN="${PLMN:-20893}"
KEY="${UE_KEY:-8baf473f2f8fd09487cccbd7097c6862}"
OPC="${UE_OPC:-8e27b6af0e692e750f32667a3b14605d}"
AMF_FIELD="${UE_AMF:-8000}"
SQN="${UE_SQN:-16f3b3f70fc2}"

echo "Obtendo token..."
TOKEN=$(curl -s -X POST "$WEBUI_URL/api/login" \
  -H 'Content-Type: application/json' \
  -d "{\"username\":\"$WEBUI_USER\",\"password\":\"$WEBUI_PASS\"}" \
  | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
[ -z "$TOKEN" ] && { echo "Falha ao obter token"; exit 1; }

# Payload JSON (duas slices: 010203 e 112233, como pede o uecfg.yaml padrão)
BODY="{\"plmnID\":\"$PLMN\",\"ueId\":\"$SUPI\",\"AuthenticationSubscription\":{\"authenticationManagementField\":\"$AMF_FIELD\",\"authenticationMethod\":\"5G_AKA\",\"opc\":{\"opcValue\":\"$OPC\"},\"permanentKey\":{\"permanentKeyValue\":\"$KEY\"},\"sequenceNumber\":\"$SQN\"},\"AccessAndMobilitySubscriptionData\":{\"gpsis\":[\"msisdn-0900000001\"],\"subscribedUeAmbr\":{\"downlink\":\"2 Gbps\",\"uplink\":\"1 Gbps\"},\"nssai\":{\"defaultSingleNssais\":[{\"sst\":1,\"sd\":\"010203\",\"isDefault\":true},{\"sst\":1,\"sd\":\"112233\",\"isDefault\":false}]}},\"SessionManagementSubscriptionData\":[{\"singleNssai\":{\"sst\":1,\"sd\":\"010203\"},\"dnnConfigurations\":{\"internet\":{\"pduSessionTypes\":{\"defaultSessionType\":\"IPV4\",\"allowedSessionTypes\":[\"IPV4\"]},\"sscModes\":{\"defaultSscMode\":\"SSC_MODE_2\",\"allowedSscModes\":[\"SSC_MODE_1\",\"SSC_MODE_2\",\"SSC_MODE_3\"]},\"5gQosProfile\":{\"5qi\":9,\"arp\":{\"priorityLevel\":8,\"preemptable\":false,\"preemptionCapability\":true}},\"sessionAmbr\":{\"uplink\":\"100 Mbps\",\"downlink\":\"100 Mbps\"}}}},{\"singleNssai\":{\"sst\":1,\"sd\":\"112233\"},\"dnnConfigurations\":{\"internet\":{\"pduSessionTypes\":{\"defaultSessionType\":\"IPV4\",\"allowedSessionTypes\":[\"IPV4\"]},\"sscModes\":{\"defaultSscMode\":\"SSC_MODE_2\",\"allowedSscModes\":[\"SSC_MODE_1\",\"SSC_MODE_2\",\"SSC_MODE_3\"]},\"5gQosProfile\":{\"5qi\":9,\"arp\":{\"priorityLevel\":8,\"preemptable\":false,\"preemptionCapability\":true}},\"sessionAmbr\":{\"uplink\":\"100 Mbps\",\"downlink\":\"100 Mbps\"}}}}],\"SmfSelectionSubscriptionData\":{\"subscribedSnssais\":[{\"sst\":1,\"sd\":\"010203\",\"dnn\":\"internet\"},{\"sst\":1,\"sd\":\"112233\",\"dnn\":\"internet\"}]},\"AmPolicyData\":{\"subscCats\":[\"free5gc\"]},\"SmPolicyData\":{\"smPolicySnssaiData\":{\"01010203\":{\"snssai\":{\"sst\":1,\"sd\":\"010203\"},\"smPolicyDnnData\":{\"internet\":{\"dnn\":\"internet\"}}},\"01112233\":{\"snssai\":{\"sst\":1,\"sd\":\"112233\"},\"smPolicyDnnData\":{\"internet\":{\"dnn\":\"internet\"}}}}},\"FlowRules\":[],\"QosFlows\":[],\"ChargingDatas\":[]}"

# Verifica se já existe (GET simples)
EXISTS=$(curl -s -o /dev/null -w '%{http_code}' -H "Token: $TOKEN" "$WEBUI_URL/api/subscriber/$SUPI/$PLMN")

if [ "$EXISTS" = "200" ]; then
  echo "Assinante $SUPI já existe; atualizando (PUT)..."
  HTTP=$(curl -s -o /dev/null -w '%{http_code}' -X PUT "$WEBUI_URL/api/subscriber/$SUPI/$PLMN" \
    -H "Token: $TOKEN" -H 'Content-Type: application/json' -d "$BODY")
  echo "PUT $SUPI → HTTP $HTTP"
else
  echo "Criando assinante $SUPI (POST)..."
  HTTP=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$WEBUI_URL/api/subscriber/$SUPI/$PLMN" \
    -H "Token: $TOKEN" -H 'Content-Type: application/json' -d "$BODY")
  echo "POST $SUPI → HTTP $HTTP"
fi
