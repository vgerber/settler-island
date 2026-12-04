#!/bin/bash
# Builds the server image and the web export and puts them on the NAS.
#   bash deploy/settlers-island/deploy.sh [-n]
# Run from anywhere; -n prints every step and changes nothing (no build, no ssh, no rsync).
# NAS connection: deploy/settlers-island/deploy.env (git-ignored; copy deploy.env.example); the environment overrides it.
# The server settings come from deploy/settlers-island/.env (git-ignored; copy .env.example).
set -euo pipefail

dry_run=false
[ "${1:-}" = "-n" ] && dry_run=true

root="$(cd "$(dirname "$0")/../.." && pwd)"
deploy_dir="$root/deploy/settlers-island"
cd "$root"

[ -f "$deploy_dir/deploy.env" ] && . "$deploy_dir/deploy.env"
: "${NAS_USER:?set NAS_USER in deploy/settlers-island/deploy.env}"
: "${NAS_HOST:?set NAS_HOST in deploy/settlers-island/deploy.env}"
: "${NAS_ROOT:?set NAS_ROOT in deploy/settlers-island/deploy.env}"
: "${NAS_MODULE_ROOT:?set NAS_MODULE_ROOT in deploy/settlers-island/deploy.env}"
NAS_PATH="${NAS_PATH:-$NAS_ROOT/settlers-island}"
NAS_RSYNC_MODULE="${NAS_RSYNC_MODULE:-$NAS_MODULE_ROOT/settlers-island}"
NAS="${NAS_USER}@${NAS_HOST}"
DOCKER=/usr/local/bin/docker
COMPOSE=/usr/local/bin/docker-compose

env_file="$deploy_dir/.env"
if [ ! -f "$env_file" ] && ! $dry_run; then
    echo "Missing $env_file; copy .env.example to .env and fill it in." >&2
    exit 1
fi

# Prints the command in a dry run, runs it otherwise.
run() {
    if $dry_run; then
        echo "[dry run] $*"
        return 0
    fi
    "$@"
}

echo "Building the server image"
run docker build -t settlers-island-server "$root/server"

echo "Building the web export"
run "$root/tools/web_build.sh" --no-serve

echo "Copying the stack files to the NAS"
# 755: the containers start as root or their own user, so no other NAS account needs write access.
run ssh "$NAS" "mkdir -p ${NAS_PATH}/data/postgres ${NAS_PATH}/web && chmod 755 ${NAS_PATH} ${NAS_PATH}/data"
run rsync -az -e ssh \
    "$deploy_dir/docker-compose.yml" "$deploy_dir/nginx.conf" "$deploy_dir/backup.sh" "$deploy_dir/restore.sh" "$env_file" \
    "${NAS}::${NAS_RSYNC_MODULE}/"
run rsync -az --delete -e ssh "$root/.build/web/" "${NAS}::${NAS_RSYNC_MODULE}/web/"

echo "Backing up the database before the restart (skipped on the first deploy)"
run ssh "$NAS" "bash ${NAS_PATH}/backup.sh predeploy"

echo "Pushing the server image to the NAS"
if $dry_run; then
    echo "[dry run] docker save settlers-island-server:latest | ssh $NAS $DOCKER load"
else
    docker save settlers-island-server:latest | ssh "$NAS" "$DOCKER load"
fi

echo "Starting the stack on the NAS"
run ssh "$NAS" "cd ${NAS_PATH} && ${COMPOSE} -f docker-compose.yml up -d --force-recreate"

echo "Done. Check: ssh $NAS \"$DOCKER ps --filter name=settlers-island\""
echo "Public address: https://vgerber.io/games/settlers-island/"
