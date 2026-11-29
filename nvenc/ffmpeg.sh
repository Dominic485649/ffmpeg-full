#!/usr/bin/env bash
# Compatibility entry; keep legacy artifact and cache paths unchanged.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../scripts/build/nvenc.sh" "$@"
