#!/usr/bin/env bash
# Reset history and official catalog inside the running TokenPulse container, then re-scan with the collector.
# Usage: bash deploy/baota/repair-history.sh [--device <device_id>] [--keep-catalog]
set -euo pipefail
cd "$(dirname "$0")/../.."
docker compose exec -T token-pulse-server node dist/repair.js "$@"
