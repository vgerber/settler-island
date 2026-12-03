#!/bin/bash
# Run ON THE NAS, nightly from a DSM scheduled task and before every deploy (deploy.sh passes the label "predeploy"):
#   bash <NAS_ROOT>/settlers-island/backup.sh [label]
#
# Writes a pg_dump (custom format, restorable with pg_restore) into backups/nightly/ and keeps the newest $KEEP.
# Hyper Backup then copies backups/ off this volume; the live data/postgres folder is never copied file by file, since
# a copy taken while Postgres writes can be inconsistent.
set -euo pipefail

NAS_PATH="$(cd "$(dirname "$0")" && pwd)"
LABEL="${1:-nightly}"
KEEP="${KEEP:-14}"
DOCKER="${DOCKER:-/usr/local/bin/docker}"
DB_CONTAINER="${DB_CONTAINER:-settlers-island-db}"
OUT="${NAS_PATH}/backups/nightly"
NAME="settlers-island-$(date +%Y-%m-%d_%H%M)-${LABEL}"

mkdir -p "${OUT}"

if ! "${DOCKER}" ps --format '{{.Names}}' | grep -qx "${DB_CONTAINER}"; then
    echo "Database container ${DB_CONTAINER} is not running; nothing to back up."
    exit 0
fi

echo "Dumping the database to ${OUT}/${NAME}.dump"
"${DOCKER}" exec "${DB_CONTAINER}" pg_dump -U settler -Fc settler_island > "${OUT}/${NAME}.dump.part"
# A dump pg_restore cannot list is broken; keep the previous ones instead.
"${DOCKER}" exec -i "${DB_CONTAINER}" pg_restore --list < "${OUT}/${NAME}.dump.part" > /dev/null
mv "${OUT}/${NAME}.dump.part" "${OUT}/${NAME}.dump"

echo "Keeping the newest ${KEEP} dumps"
ls -1 "${OUT}"/settlers-island-*.dump | sort | head -n -"${KEEP}" | while read -r old; do rm -f -- "${old}"; done

echo "Backup ${NAME} done ($(du -h "${OUT}/${NAME}.dump" | cut -f1))"
