#!/usr/bin/env bash
# Compatibility entry point. The maintained implementation lives in scripts/build/.
set -Eeuo pipefail
CODE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$CODE_ROOT/scripts/build/full.sh" "$@"
