#!/bin/bash
# Run ON THE NAS: replaces the database with a dump from backup.sh.
#   bash <NAS_ROOT>/settlers-island/restore.sh backups/nightly/settlers-island-<stamp>-<label>.dump
# The game server is stopped meanwhile; running games continue from the restored action log afterwards.
set -euo pipefail

NAS_PATH="$(cd "$(dirname "$0")" && pwd)"
DOCKER="${DOCKER:-/usr/local/bin/docker}"
COMPOSE="${COMPOSE:-/usr/local/bin/docker-compose}"
DB_CONTAINER="${DB_CONTAINER:-settlers-island-db}"
DUMP_FILE="${1:?usage: restore.sh <dump file>}"
[ -f "${DUMP_FILE}" ] || DUMP_FILE="${NAS_PATH}/${DUMP_FILE}"

if [ ! -f "${DUMP_FILE}" ]; then
    echo "Dump file not found: ${DUMP_FILE}" >&2
    exit 1
fi

echo "Stopping the server"
"${COMPOSE}" -f "${NAS_PATH}/docker-compose.yml" stop settlers-island-server

echo "Dropping and recreating the database"
"${DOCKER}" exec "${DB_CONTAINER}" psql -U settler -d postgres -c "DROP DATABASE IF EXISTS settler_island WITH (FORCE);"
"${DOCKER}" exec "${DB_CONTAINER}" psql -U settler -d postgres -c "CREATE DATABASE settler_island;"

echo "Restoring ${DUMP_FILE}"
"${DOCKER}" exec -i "${DB_CONTAINER}" pg_restore -U settler -d settler_island --no-owner --no-acl < "${DUMP_FILE}"

echo "Starting the server"
"${COMPOSE}" -f "${NAS_PATH}/docker-compose.yml" start settlers-island-server

echo "Restore complete"
