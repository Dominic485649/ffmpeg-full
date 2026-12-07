#!/usr/bin/env bash
# Install the Homebrew Linux x86_64 bottle as a project-local UCRT cross toolchain.

gcc16_mingw_ready() {
  local prefix="$1" expected_version="${2:-}" tool version
  for tool in gcc g++ gcc-ar gcc-ranlib strip windres dlltool objdump; do
    [[ -x "$prefix/bin/$TARGET-$tool" ]] || return 1
  done
  version="$("$prefix/bin/$TARGET-gcc" -dumpfullversion)" || return 1
  [[ "$version" =~ ^16\.[0-9]+\.[0-9]+$ && "$version" == "${expected_version:-$version}" ]] || return 1
  [[ "$("$prefix/bin/$TARGET-g++" -dumpfullversion)" == "$version" ]] || return 1
  [[ "$("$prefix/bin/$TARGET-gcc" -dumpmachine)" == "$TARGET" ]]
}

gcc16_mingw_prefix() {
  local active releases
  active="$(realpath -e -- "$GCC16_MINGW_DIR/current")" || return 1
  releases="$(realpath -e -- "$GCC16_MINGW_DIR/releases")" || return 1
  [[ "$(dirname -- "$active")" == "$releases" && -f "$active/.bottle-sha256" ]] || return 1
  gcc16_mingw_ready "$active" || return 1
  printf '%s\n' "$active"
}

gcc16_mingw_host_tools() {
  local tool library cache missing=0
  for tool in curl python3 patchelf readelf tar sha256sum ldconfig; do
    command -v "$tool" >/dev/null 2>&1 || missing=1
  done
  cache="$(ldconfig -p 2>/dev/null || true)"
  for library in libgmp.so.10 libisl.so.23 libmpc.so.3 libmpfr.so.6 libz.so.1 libzstd.so.1; do
    [[ "$cache" == *"$library "* ]] || missing=1
  done
  if (( missing )); then
    command -v apt-get >/dev/null || {
      echo 'GCC 16 needs curl, Python 3, patchelf, binutils and the host GMP, ISL, MPC, MPFR, zlib and Zstandard libraries.' >&2
      return 1
    }
    as_root apt-get update || return 1
    as_root apt-get install -y --no-install-recommends ca-certificates curl python3 patchelf \
      binutils tar coreutils libc-bin libgmp10 libisl23 libmpc3 libmpfr6 zlib1g libzstd1
  fi
}

gcc16_mingw_curl() {
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 2 --connect-timeout 15 --max-time "$SOURCE_DOWNLOAD_TIMEOUT" "$@"
}

gcc16_mingw_bottle_info() {
  gcc16_mingw_curl https://formulae.brew.sh/api/formula/mingw-w64.json | python3 -I -c '
import json
import re
import sys

formula = json.load(sys.stdin)
versions = [
    match[1] for name in formula["executables"]
    if (match := re.fullmatch(r"x86_64-w64-mingw32-gcc-(16\.\d+\.\d+)", name))
]
if not versions:
    sys.exit("The current Homebrew Linux MinGW-w64 bottle does not provide GCC 16.")
version = max(versions, key=lambda value: tuple(map(int, value.split("."))))
keg = formula["versions"]["stable"]
revision = formula["revision"]
digest = formula["bottle"]["stable"]["files"]["x86_64_linux"]["sha256"]
if not re.fullmatch(r"\d+(?:\.\d+)+", keg) or type(revision) is not int or revision < 0:
    sys.exit("Invalid Homebrew MinGW-w64 package version.")
if not re.fullmatch(r"[a-f0-9]{64}", digest):
    sys.exit("Invalid Homebrew MinGW-w64 bottle digest.")
print(version, f"{keg}_{revision}" if revision else keg, digest)
'
}

gcc16_mingw_relocate() {
  local prefix="$1" loader=/lib64/ld-linux-x86-64.so.2 file interpreter runpath
  local -a flags
  [[ -x "$loader" ]] || { echo "Missing native glibc loader: $loader" >&2; return 1; }
  # The bottle path substitution also touches COFF startup objects. Restore
  # the original path lengths so the recorded COFF section offsets stay valid.
  python3 -I - "$prefix" <<'PYCOFF' || return 1
from pathlib import Path
import sys

for path in Path(sys.argv[1]).rglob("*.o"):
    if path.is_symlink():
        continue
    data = path.read_bytes()
    if data.startswith(b"\x64\x86"):
        restored = data.replace(b"@@HOMEBREW_CELLAR@@", b"/home/linuxbrew/.linuxbrew/Cellar")
        restored = restored.replace(b"@@HOMEBREW_PREFIX@@", b"/home/linuxbrew/.linuxbrew")
        if restored != data:
            path.write_bytes(restored)
PYCOFF
  while IFS= read -r -d '' file; do
    readelf -h "$file" >/dev/null 2>&1 || continue
    flags=()
    interpreter="$(patchelf --print-interpreter "$file" 2>/dev/null || true)"
    if [[ "$interpreter" == '@@HOMEBREW_PREFIX@@/lib/ld.so' ]]; then
      flags+=(--set-interpreter "$loader")
    fi
    runpath="$(patchelf --print-rpath "$file" 2>/dev/null || true)"
    if [[ "$runpath" == *'@@HOMEBREW_PREFIX@@'* ]]; then
      # Use the host's ABI-compatible libraries for native compiler processes.
      flags+=(--remove-rpath)
    fi
    if (( ${#flags[@]} )); then
      patchelf "${flags[@]}" "$file" || return 1
    fi
  done < <(find "$prefix" -type f -perm /111 -print0)
}

gcc16_mingw_verify() (
  local prefix="$1" version="$2" work="$3" imports
  gcc16_mingw_ready "$prefix" "$version" || return 1
  export PATH="$prefix/bin:$PATH"
  cd "$work" || return 1
  printf '%s\n' 'int gcc16_probe(void) { return 0; }' > lto-probe.c
  cat > lto-main.cpp <<'EOF'
#include <cstdio>
extern "C" int gcc16_probe();
int main() { std::puts("GCC 16 MinGW-w64 LTO"); return gcc16_probe(); }
EOF
  "$TARGET-gcc" -O2 -flto=auto -c lto-probe.c -o lto-probe.o || return 1
  "$TARGET-gcc-ar" rcs liblto-probe.a lto-probe.o || return 1
  "$TARGET-gcc-ranlib" liblto-probe.a || return 1
  if ! "$TARGET-g++" -v -O2 -flto=auto -fuse-linker-plugin lto-main.cpp liblto-probe.a \
      -o lto-probe.exe > lto-link.log 2>&1; then
    cat lto-link.log >&2
    return 1
  fi
  grep -Fq -- '-fwpa' lto-link.log || { echo 'GCC LTO did not run during the test link.' >&2; return 1; }
  imports="$("$TARGET-objdump" -p lto-probe.exe)" || return 1
  grep -Fq 'file format pei-x86-64' <<< "$imports" || return 1
  grep -Eiq 'DLL Name: (ucrtbase\.dll|api-ms-win-crt-)' <<< "$imports" || {
    echo 'The GCC 16 test executable did not import the Universal CRT.' >&2
    return 1
  }
)

gcc16_mingw_install_locked() (
  local active info version keg digest release work token
  if [[ "${TOOLCHAIN_REFRESH:-1}" == 0 ]] && active="$(gcc16_mingw_prefix 2>/dev/null)"; then
    printf 'Using installed GCC 16 toolchain: %s\n' "$active"
    return 0
  fi
  gcc16_mingw_host_tools || return 1
  info="$(gcc16_mingw_bottle_info)" || return 1
  read -r version keg digest <<< "$info"
  local releases="$GCC16_MINGW_DIR/releases" current="$GCC16_MINGW_DIR/current"
  if [[ -e "$current" && ! -L "$current" ]]; then
    echo "Expected a toolchain symlink: $current" >&2
    return 1
  fi
  mkdir -p -- "$releases" || return 1
  release="$releases/$version-$digest"
  if [[ -e "$release" || -L "$release" ]]; then
    if [[ -L "$release" || ! -f "$release/.bottle-sha256" || "$(cat "$release/.bottle-sha256")" != "$digest" ]] \
        || ! gcc16_mingw_ready "$release" "$version"; then
      echo "Invalid existing GCC 16 release: $release" >&2
      return 1
    fi
  fi
  if [[ "$(realpath -e -- "$current" 2>/dev/null || true)" == "$release" ]]; then
    printf 'GCC %s toolchain is current: %s\n' "$version" "$current"
    return 0
  fi

  work="$(mktemp -d -- "$releases/.install.XXXXXXXX")" || return 1
  trap 'rm -rf -- "$work"' EXIT
  if [[ ! -d "$release" ]]; then
    printf 'Downloading GCC %s for Windows x64 from Homebrew.\n' "$version"
    token="$(gcc16_mingw_curl 'https://ghcr.io/token?service=ghcr.io&scope=repository%3Ahomebrew%2Fcore%2Fmingw-w64%3Apull' \
      | python3 -I -c 'import json, sys; print(json.load(sys.stdin)["token"])')" || return 1
    gcc16_mingw_curl -H "Authorization: Bearer $token" -o "$work/bottle.tar.gz" \
      "https://ghcr.io/v2/homebrew/core/mingw-w64/blobs/sha256:$digest" || return 1
    printf '%s  %s\n' "$digest" "$work/bottle.tar.gz" | sha256sum -c --strict || return 1
    mkdir -- "$work/prefix" || return 1
    tar -xzf "$work/bottle.tar.gz" -C "$work/prefix" --no-same-owner --no-same-permissions \
      --strip-components=3 -- "mingw-w64/$keg/toolchain-x86_64" || return 1
    gcc16_mingw_relocate "$work/prefix" || return 1
    printf 'Checking GCC %s, UCRT and LTO.\n' "$version"
    gcc16_mingw_verify "$work/prefix" "$version" "$work" || return 1
    printf '%s\n' "$digest" > "$work/prefix/.bottle-sha256" || return 1
    mv -T -- "$work/prefix" "$release" || return 1
  fi
  ln -s -- "releases/${release##*/}" "$work/current" || return 1
  mv -Tf -- "$work/current" "$current" || return 1
  printf 'Installed GCC %s with UCRT and LTO: %s\n' "$version" "$current"
)

install_gcc16_mingw() {
  if [[ "$OSTYPE" != linux* || "$(uname -m)" != x86_64 || "$TARGET" != x86_64-w64-mingw32 ]]; then
    echo 'The GCC 16 installer requires an x86_64 Linux/WSL host and the x86_64-w64-mingw32 target.' >&2
    return 1
  fi
  GCC16_MINGW_DIR="$(realpath -m -- "$GCC16_MINGW_DIR")" || return 1
  ffbuild_cache_lock "$GCC16_MINGW_DIR/.install.lock" gcc16_mingw_install_locked
}
