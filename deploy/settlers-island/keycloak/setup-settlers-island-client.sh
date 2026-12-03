#!/usr/bin/env bash
# Creates or updates the settlers-island-web client in an existing Keycloak realm from settlers-island-web-client.json.
# Idempotent: running it again rolls out an edit of the JSON. It does not touch the realm or any other client.
#
#   ./setup-settlers-island-client.sh [keycloak-url]       default https://auth.vgerber.io
# Env: KC_ADMIN_USER (default admin), KC_ADMIN_PASSWORD (prompted if unset), KC_REALM (default vgerber).
set -euo pipefail
cd "$(dirname "$0")"

URL="${1:-https://auth.vgerber.io}"
REALM="${KC_REALM:-vgerber}"
ADMIN="${KC_ADMIN_USER:-admin}"
FILE=settlers-island-web-client.json

if [ -z "${KC_ADMIN_PASSWORD:-}" ]; then
  read -rsp "Keycloak admin password for $ADMIN@$URL: " KC_ADMIN_PASSWORD
  echo
fi

TOKEN=$(curl -sf -X POST "$URL/realms/master/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=admin-cli -d "username=$ADMIN" \
  --data-urlencode "password=$KC_ADMIN_PASSWORD" | jq -r .access_token)
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] || { echo "admin login failed" >&2; exit 1; }

# Prints the status code; the response body lands in $BODY.
kc() {
  local method=$1 path=$2
  BODY=$(mktemp)
  curl -sS -o "$BODY" -w '%{http_code}' -X "$method" "$URL/admin/realms$path" \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
    ${3+--data "$3"}
}

client_id=$(jq -r .clientId "$FILE")
kc GET "/$REALM/clients?clientId=$client_id" >/dev/null
id=$(jq -r '.[0].id // empty' "$BODY")
if [ -n "$id" ]; then
  status=$(kc PUT "/$REALM/clients/$id" "$(cat "$FILE")")
  action=updated
else
  status=$(kc POST "/$REALM/clients" "$(cat "$FILE")")
  action=created
fi
case "$status" in
  2??) echo "client $client_id in realm $REALM: $action" ;;
  *) echo "Keycloak answered $status: $(cat "$BODY")" >&2; exit 1 ;;
esac
