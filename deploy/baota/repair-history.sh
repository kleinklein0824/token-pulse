#!/usr/bin/env bash
# Reset history and official catalog inside the running TokenPulse container, then re-scan with the collector.
# Usage (deployed bundle root): bash repair-history.sh [--device <device_id>] [--keep-catalog]
# Usage (repository checkout):   bash deploy/baota/repair-history.sh [...]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/docker-compose.yml" ]; then
  cd "$SCRIPT_DIR"
elif [ -f "$SCRIPT_DIR/../../docker-compose.yml" ]; then
  cd "$SCRIPT_DIR/../.."
else
  echo "docker-compose.yml not found near $SCRIPT_DIR" >&2
  exit 1
fi
docker compose exec -T token-pulse-server node dist/repair.js "$@"
