#!/usr/bin/env bash
set -Eeuo pipefail
export FFBUILD_FIXED_CACHE="${FFBUILD_FIXED_CACHE:-1}" FFBUILD_BACKUP_PRODUCTS="${FFBUILD_BACKUP_PRODUCTS:-0}"

code_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
default_profile=full
profile="$default_profile"

if [[ -z "${1:-}" ]]; then
  set -- all
fi

case "$1" in
  help|-h|--help)
    printf 'Usage: %s [full|nvenc|qsv|nmr] [all|update|build|clean] [args...]\n' "$0"
    printf '       %s [all|update|build|clean] [profile] [args...]\n' "$0"
    printf '       %s tool [gcc16]\nDefault profile: %s\n' "$0" "$default_profile"
    exit 0
    ;;
  tool)
    exec "$code_root/scripts/build/full.sh" "$@"
    ;;
  full|nvenc|qsv|nmr)
    profile="$1"
    shift
    ;;
  all|update|build|clean)
    command="$1"
    shift
    case "${1:-}" in
      full|nvenc|qsv|nmr) profile="$1"; shift ;;
    esac
    set -- "$command" "$@"
    ;;
  *)
    printf 'Unknown build command or profile: %s\n' "$1" >&2
    exit 2
    ;;
esac

exec "$code_root/scripts/build/$profile.sh" "$@"
