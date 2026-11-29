#!/usr/bin/env bash
# Compatibility entry point. Existing Windows/Linux NMR features are unchanged.
set -Eeuo pipefail
CODE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$CODE_ROOT/scripts/build/nmr.sh" "$@"
