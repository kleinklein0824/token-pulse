#!/usr/bin/env sh
# Thin POSIX wrapper around install-skill.mjs. Usage: scripts/install-skill.sh --dir <skills-dir>
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec node "$SCRIPT_DIR/install-skill.mjs" "$@"
