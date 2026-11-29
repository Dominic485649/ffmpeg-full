#!/usr/bin/env bash
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
export PYTHONIOENCODING=UTF-8
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/workspace.sh"
OUTPUT_DIR="$ROOT/nmr"
TARGET="${TARGET:-x86_64-w64-mingw32}"
LLVM_MINGW_ROOT="${LLVM_MINGW_ROOT:-/usr/local/llvm-mingw}"
TOOLCHAIN_ROOT="${TOOLCHAIN_ROOT:-/usr/local}"
JOBS="${JOBS:-$(nproc)}"
FFMPEG_JOBS="${FFMPEG_JOBS:-$JOBS}"
CPU_FLAGS="${CPU_FLAGS:--march=x86-64-v3 -mtune=generic}"
OPT_FLAGS="${OPT_FLAGS:--O3 -pipe -DNDEBUG $CPU_FLAGS -ffunction-sections -fdata-sections -flto=thin}"
FFMPEG_REF="${FFMPEG_REF:-master}"

WIN_PREFIX="$ROOT/bin_nmr_win"
LINUX_PREFIX="$ROOT/bin_nmr_linux"
BUILDROOT="$ROOT/build_nmr"
CURRENT_STAGE=""

DEMUXERS=(
  aac ac3 aiff ape asf caf dts eac3 flac matroska mov mp3 mlp ogg tak truehd tta wav wv
  pcm_alaw pcm_mulaw pcm_s8 pcm_u8
  pcm_s16le pcm_s16be pcm_u16le pcm_u16be
  pcm_s24le pcm_s24be pcm_u24le pcm_u24be
  pcm_s32le pcm_s32be pcm_u32le pcm_u32be
  pcm_f32le pcm_f32be pcm_f64le pcm_f64be
)
DECODERS=(
  aac aac_latm ac3 alac ape dca eac3 flac mjpeg mlp mp1 mp2 mp3 opus tak truehd tta vorbis wavpack
  wmav1 wmav2 wmapro wmalossless
  adpcm_ima_wav adpcm_ms adpcm_ima_qt adpcm_ima_dk3 adpcm_ima_dk4
  adpcm_yamaha adpcm_swf adpcm_g722 adpcm_g726 adpcm_g726le
  pcm_alaw pcm_mulaw pcm_s8 pcm_u8
  pcm_s16le pcm_s16be pcm_u16le pcm_u16be
  pcm_s24le pcm_s24be pcm_u24le pcm_u24be
  pcm_s32le pcm_s32be pcm_u32le pcm_u32be
  pcm_f32le pcm_f32be pcm_f64le pcm_f64be
)
PARSERS=(aac aac_latm ac3 dca flac mjpeg mlp mpegaudio opus png tak vorbis)
BSFS=(aac_adtstoasc)

usage() {
  cat <<EOF
Usage:
  ./ffmpeg.sh all
  ./ffmpeg.sh update
  ./ffmpeg.sh build [win|linux|all]
  ./ffmpeg.sh clean

Outputs:
  $OUTPUT_DIR/win/ffmpeg.exe
  $OUTPUT_DIR/linux/ffmpeg
EOF
}

on_error() {
  local code=$?
  echo "Build failed: ${CURRENT_STAGE:-unknown} (exit=$code)" >&2
  exit "$code"
}
trap on_error ERR

need_cmd() { command -v "$1" >/dev/null 2>&1 || { echo "missing command: $1"; exit 1; }; }

git_retry() {
  local attempt
  for attempt in 1 2 3 4; do
    if (( attempt % 2 == 1 )); then
      "$@" && return 0
    else
      env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy "$@" && return 0
    fi
    echo "git command failed ($attempt/4), retrying..." >&2
    sleep "$((attempt * 5))"
  done
  return 1
}

source_dir() {
  ffbuild_source_dir "$1"
}

clone_if_missing() {
  local name="$1" dir url
  dir="$(source_dir "$name")"
  [[ -d "$dir/.git" ]] && return 0
  case "$name" in
    ffmpeg-source) url="https://github.com/FFmpeg/FFmpeg.git" ;;
    libsoxr) url="https://github.com/chirlu/soxr.git" ;;
  esac
  git_retry git clone --filter=blob:none "$url" "$dir"
}

update_one() {
  local name="$1" dir ref
  clone_if_missing "$name"
  dir="$(source_dir "$name")"
  ffbuild_verify_source_clean "$dir" || return 1
  git_retry git -C "$dir" fetch --tags --prune --force origin
  if [[ "$name" == "ffmpeg-source" ]]; then
    ref="$FFMPEG_REF"
    git -C "$dir" checkout "$ref" 2>/dev/null || git -C "$dir" switch "$ref"
    git_retry git -C "$dir" pull --ff-only origin "$ref"
  else
    ref="$(git -C "$dir" tag -l | grep -E '^v?[0-9]+(\.[0-9]+)+$' | sort -V | tail -n1)"
    [[ -n "$ref" ]] || { echo "no stable libsoxr tag found"; exit 1; }
    git -C "$dir" switch --detach "$ref" 2>/dev/null || git -C "$dir" checkout --detach "$ref"
  fi
  printf '%s: ref=%s commit=%s\n' "$name" "$ref" "$(git -C "$dir" rev-parse HEAD)"
}

run_update() {
  update_one ffmpeg-source
  update_one libsoxr
  echo "== Source version manifest =="
  local name dir
  for name in ffmpeg-source libsoxr; do
    dir="$(source_dir "$name")"
    printf '%-16s ref=%-20s commit=%s\n' "$name" \
      "$(git -C "$dir" describe --tags --always)" \
      "$(git -C "$dir" rev-parse --short=12 HEAD)"
  done
}

verify_managed_toolchains() {
  local expected_mingw expected_llvm refresh="${TOOLCHAIN_REFRESH:-1}"
  local marker
  for marker in "$LLVM_MINGW_ROOT/.asset_url" "$TOOLCHAIN_ROOT/.llvm-linux-release" \
    "$TOOLCHAIN_ROOT/cmake/.asset_url" "$TOOLCHAIN_ROOT/ninja/.asset_url" "$TOOLCHAIN_ROOT/nasm/.tag"; do
    [[ -s "$marker" ]] || { echo "Managed toolchain marker missing: $marker; run ../full/ffmpeg.sh tool" >&2; return 1; }
  done
  case "$refresh" in
    0) echo 'Reuse installed NMR toolchains by request (TOOLCHAIN_REFRESH=0).'; return 0 ;;
    1) ;;
    *) echo 'TOOLCHAIN_REFRESH must be 0 or 1' >&2; return 1 ;;
  esac
  read -r expected_mingw expected_llvm < <(python3 -I - <<'PYTOOLS'
import json, re, time, urllib.request
def get_json(url):
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                return json.load(r)
        except Exception:
            if attempt == 3:
                raise
            time.sleep(5 * (attempt + 1))
mingw = get_json('https://api.github.com/repos/mstorsjo/llvm-mingw/releases/latest')
rx = re.compile(r'^llvm-mingw-.*-ucrt-ubuntu-22\.04-x86_64\.tar\.xz$')
asset = next((a['browser_download_url'] for a in mingw.get('assets', []) if rx.match(a['name'])), None)
if not asset:
    raise SystemExit('latest llvm-mingw asset not found')
llvm = get_json('https://api.github.com/repos/llvm/llvm-project/releases/latest')['tag_name']
print(asset, llvm)
PYTOOLS
  )
  [[ -f "$LLVM_MINGW_ROOT/.asset_url" && "$(cat "$LLVM_MINGW_ROOT/.asset_url")" == "$expected_mingw" ]] || {
    echo "llvm-mingw is stale; run ../full/ffmpeg.sh tool"
    exit 1
  }
  [[ -f "$TOOLCHAIN_ROOT/.llvm-linux-release" && "$(cat "$TOOLCHAIN_ROOT/.llvm-linux-release")" == "$expected_llvm" ]] || {
    echo "native LLVM is stale; run ../full/ffmpeg.sh tool"
    exit 1
  }
}

check_tools() {
  need_cmd cmake; need_cmd ninja; need_cmd make; need_cmd pkg-config; need_cmd nasm; need_cmd readelf; need_cmd file
  verify_managed_toolchains
  for tool in "$TARGET-clang" "$TARGET-clang++" llvm-ar llvm-ranlib llvm-strip llvm-objdump; do
    [[ -x "$LLVM_MINGW_ROOT/bin/$tool" ]] || { echo "missing $LLVM_MINGW_ROOT/bin/$tool"; exit 1; }
  done
  for tool in clang-linux clang++-linux ld.lld-linux llvm-ar-linux llvm-ranlib-linux llvm-strip-linux; do need_cmd "$tool"; done
}

stage_src() {
  local name="$1" src dst
  src="$(source_dir "$name")"
  [[ -d "$src" ]] || { echo "missing source: $src; run ./ffmpeg.sh update"; exit 1; }
  dst="$BUILDROOT/_src/$name-$2"
  ffbuild_assert_staging_path "$BUILDROOT" "$dst" "$src" || return 1
  rm -rf -- "$dst" || return 1
  mkdir -p "$(dirname "$dst")" || return 1
  cp -a -- "$src" "$dst" || return 1
  printf '%s\n' "$dst"
}

build_soxr() {
  local platform="$1" prefix="$2" src bld cc ar ranlib system_args=()
  CURRENT_STAGE="soxr-$platform"
  src="$(stage_src libsoxr "$platform")"
  bld="$BUILDROOT/soxr-$platform"
  rm -rf "$bld"
  if [[ "$platform" == "win" ]]; then
    cc="$LLVM_MINGW_ROOT/bin/$TARGET-clang"
    ar="$LLVM_MINGW_ROOT/bin/llvm-ar"
    ranlib="$LLVM_MINGW_ROOT/bin/llvm-ranlib"
    system_args=(-DCMAKE_SYSTEM_NAME=Windows -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_RC_COMPILER="$LLVM_MINGW_ROOT/bin/$TARGET-windres")
  else
    cc="$(command -v clang-linux)"
    ar="$(command -v llvm-ar-linux)"
    ranlib="$(command -v llvm-ranlib-linux)"
  fi
  cmake -S "$src" -B "$bld" -G Ninja \
    "${system_args[@]}" \
    -DCMAKE_C_COMPILER="$cc" \
    -DCMAKE_AR="$ar" \
    -DCMAKE_RANLIB="$ranlib" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="$OPT_FLAGS" \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_EXAMPLES=OFF \
    -DWITH_OPENMP=OFF \
    -DWITH_LSR_BINDINGS=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.10
  cmake --build "$bld" --parallel "$JOBS"
  cmake --install "$bld"
}

have_item() {
  "$1/configure" "$2" | tr '[:space:]' '\n' | grep -Fx "$3" >/dev/null
}

add_item() {
  local src="$1" list="$2" name="$3" flag="$4"
  have_item "$src" "$list" "$name" || { echo "FFmpeg does not provide $name in $list"; exit 1; }
  CONFIGURE+=("$flag=$name")
}

validate_config() {
  local cfg="$1" unexpected line name allowed
  grep -q '^CONFIG_AAC_ENCODER=yes$' "$cfg" || { echo "AAC encoder disabled"; exit 1; }
  grep -q '^CONFIG_LIBSOXR=yes$' "$cfg" || { echo "libsoxr disabled"; exit 1; }
  grep -q '^CONFIG_ARESAMPLE_FILTER=yes$' "$cfg" || { echo "aresample disabled"; exit 1; }
  unexpected="$(grep -E '^CONFIG_.*_ENCODER=yes$' "$cfg" | grep -Ev 'CONFIG_(AAC|FRAME_THREAD)_ENCODER=yes' || true)"
  [[ -z "$unexpected" ]] || { echo "unexpected encoders:"; printf '%s\n' "$unexpected"; exit 1; }
  grep -q '^CONFIG_WRAPPED_AVFRAME_ENCODER=yes$' "$cfg" && { echo "wrapped_avframe enabled"; exit 1; }
  grep -q '^CONFIG_XSTACK_FILTER=yes$' "$cfg" && { echo "xstack unexpectedly enabled"; exit 1; }
  for name in "${PARSERS[@]}"; do
    grep -q "^CONFIG_${name^^}_PARSER=yes$" "$cfg" || { echo "parser disabled: $name"; exit 1; }
  done
  for name in "${BSFS[@]}"; do
    grep -q "^CONFIG_${name^^}_BSF=yes$" "$cfg" || { echo "bsf disabled: $name"; exit 1; }
  done
  while IFS= read -r line; do
    [[ "$line" =~ ^CONFIG_([A-Z0-9_]+)_DECODER=yes$ ]] || continue
    name="${BASH_REMATCH[1],,}"
    allowed=0
    for unexpected in "${DECODERS[@]}"; do
      [[ "$name" == "$unexpected" ]] && { allowed=1; break; }
    done
    [[ "$allowed" == "1" ]] || { echo "unexpected decoder: $name"; exit 1; }
  done < "$cfg"
}

build_ffmpeg() {
  local platform="$1" prefix="$2" src bld cc cxx ar ranlib strip ldflags extra_libs target_args=()
  CURRENT_STAGE="ffmpeg-$platform"
  src="$(stage_src ffmpeg-source "$platform")"
  if [[ "$platform" == "win" ]]; then
    "$ROOT/shared-patches/apply-ffmpeg-patches.sh" "$src" nmr
  fi
  python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" ffmpeg-restricted-cli "$src"
  bld="$BUILDROOT/ffmpeg-$platform"
  rm -rf "$bld"
  mkdir -p "$bld"
  if [[ "$platform" == "win" ]]; then
    cc="$LLVM_MINGW_ROOT/bin/$TARGET-clang"
    cxx="$LLVM_MINGW_ROOT/bin/$TARGET-clang++"
    ar="$LLVM_MINGW_ROOT/bin/llvm-ar"
    ranlib="$LLVM_MINGW_ROOT/bin/llvm-ranlib"
    strip="$LLVM_MINGW_ROOT/bin/llvm-strip"
    ldflags="-L$prefix/lib -static -Wl,--gc-sections -fuse-ld=lld -flto=thin"
    extra_libs="-lpthread"
    target_args=(--arch=x86_64 --target-os=mingw32 --cross-prefix="$TARGET-" --enable-cross-compile --enable-w32threads --disable-pthreads)
  else
    cc="$(command -v clang-linux)"
    cxx="$(command -v clang++-linux)"
    ar="$(command -v llvm-ar-linux)"
    ranlib="$(command -v llvm-ranlib-linux)"
    strip="$(command -v llvm-strip-linux)"
    ldflags="-L$prefix/lib -static -Wl,--gc-sections -fuse-ld=lld -flto=thin"
    extra_libs="-lm -ldl -lpthread"
    target_args=(--arch=x86_64 --enable-pthreads --disable-w32threads)
  fi

  CONFIGURE=(
    "$src/configure"
    --prefix="$prefix"
    --bindir="$prefix/bin"
    "${target_args[@]}"
    --cc="$cc" --cxx="$cxx" --ld="$cxx" --ar="$ar" --ranlib="$ranlib" --strip="$strip"
    --pkg-config=pkg-config --pkg-config-flags=--static
    --optflags="$OPT_FLAGS"
    --extra-cflags="-I$prefix/include"
    --extra-ldflags="$ldflags"
    --extra-libs="$extra_libs"
    --disable-autodetect --disable-everything --disable-nonfree
    --disable-shared --enable-static --enable-lto=thin
    --disable-debug --disable-doc --disable-network --disable-avdevice --disable-swscale
    --disable-programs --enable-ffmpeg --disable-ffprobe --disable-ffplay
    --disable-iconv --enable-libsoxr
  )
  add_item "$src" --list-encoders aac --enable-encoder
  for name in "${DECODERS[@]}"; do add_item "$src" --list-decoders "$name" --enable-decoder; done
  for name in "${DEMUXERS[@]}"; do add_item "$src" --list-demuxers "$name" --enable-demuxer; done
  add_item "$src" --list-muxers ipod --enable-muxer
  add_item "$src" --list-filters aresample --enable-filter
  add_item "$src" --list-protocols file --enable-protocol
  for name in "${PARSERS[@]}"; do add_item "$src" --list-parsers "$name" --enable-parser; done
  for name in "${BSFS[@]}"; do add_item "$src" --list-bsfs "$name" --enable-bsf; done

  pushd "$bld" >/dev/null
  export PKG_CONFIG_PATH="$prefix/lib/pkgconfig" PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
  printf '%q ' "${CONFIGURE[@]}"; echo
  "${CONFIGURE[@]}"
  validate_config ffbuild/config.mak
  make -j"$FFMPEG_JOBS"
  make install
  popd >/dev/null
  "$strip" "$prefix/bin/ffmpeg"* || true
}

check_windows_imports() {
  local exe="$1" bad
  bad="$("$LLVM_MINGW_ROOT/bin/llvm-objdump" -p "$exe" | sed -n 's/^[[:space:]]*DLL Name: //p' | tr -d '\r' | grep -Eiv '^(api-ms-win-.*|ext-ms-.*|kernel32\.dll|ntdll\.dll|ucrtbase\.dll|msvcrt\.dll|vcruntime.*\.dll|advapi32\.dll|bcrypt\.dll|shell32\.dll|ws2_32\.dll|user32\.dll)$' || true)"
  [[ -z "$bad" ]] || { echo "non-system DLL imports:"; printf '%s\n' "$bad"; exit 1; }
}

verify_binary() {
  local platform="$1" exe="$2" encoders decoders ldd_output
  local encoder_names=() video_decoder_names=()
  [[ -x "$exe" ]] || { echo "missing output: $exe"; exit 1; }
  encoders="$("$exe" -hide_banner -encoders 2>/dev/null | tr -d '\r')"
  grep -q '[[:space:]]aac[[:space:]]' <<< "$encoders" || { echo "AAC encoder missing"; exit 1; }
  mapfile -t encoder_names < <(awk '$1 ~ /^[VAS][A-Z.]{5}$/ && $2 != "=" { print $2 }' <<< "$encoders")
  [[ "${#encoder_names[@]}" -eq 1 && "${encoder_names[0]}" == "aac" ]] || {
    echo "unexpected runtime encoders: ${encoder_names[*]:-none}"
    exit 1
  }
  grep -q 'nmr' <<< "$("$exe" -hide_banner -h encoder=aac 2>&1)" || { echo "NMR coder missing"; exit 1; }
  decoders="$("$exe" -hide_banner -decoders 2>/dev/null | tr -d '\r')"
  mapfile -t video_decoder_names < <(awk '$1 ~ /^V[A-Z.]{5}$/ && $2 != "=" { print $2 }' <<< "$decoders")
  [[ "${video_decoder_names[*]:-}" == "mjpeg" ]] || {
    echo "unexpected video decoders: ${video_decoder_names[*]:-none}"
    exit 1
  }
  if [[ "$platform" == "win" ]]; then
    check_windows_imports "$exe"
  else
    readelf -d "$exe" 2>/dev/null | grep -q NEEDED && { echo "Linux binary is dynamically linked"; exit 1; }
    file "$exe" | grep -q 'statically linked' || { echo "file does not report a static Linux executable"; exit 1; }
    ldd_output="$(LC_ALL=C ldd "$exe" 2>&1 || true)"
    grep -Eq 'not a dynamic executable|statically linked' <<< "$ldd_output" || { echo "ldd reports dynamic dependencies"; exit 1; }
  fi
}

build_target() {
  local platform="$1" prefix output
  if [[ "$platform" == "win" ]]; then prefix="$WIN_PREFIX"; output="$OUTPUT_DIR/win/ffmpeg.exe"; else prefix="$LINUX_PREFIX"; output="$OUTPUT_DIR/linux/ffmpeg"; fi
  ffbuild_assert_generated_directory "$BUILDROOT" || return 1
  ffbuild_remove_generated_tree "$prefix" || return 1
  mkdir -p "$prefix"
  build_soxr "$platform" "$prefix"
  build_ffmpeg "$platform" "$prefix"
  mkdir -p "$(dirname "$output")"
  if [[ "$platform" == "win" ]]; then cp -f "$prefix/bin/ffmpeg.exe" "$output"; else cp -f "$prefix/bin/ffmpeg" "$output"; fi
  chmod +x "$output"
  verify_binary "$platform" "$output"
  echo "Built: $output"
}

run_build() {
  check_tools
  case "${1:-all}" in
    win) build_target win ;;
    linux) build_target linux ;;
    all) build_target win; build_target linux ;;
    *) usage; exit 1 ;;
  esac
}

run_clean() {
  local path
  local -a paths=("$WIN_PREFIX" "$LINUX_PREFIX" "$BUILDROOT" "$OUTPUT_DIR/win" "$OUTPUT_DIR/linux")
  for path in "${paths[@]}"; do
    ffbuild_assert_generated_directory "$path" || return 1
  done
  for path in "${paths[@]}"; do
    ffbuild_remove_generated_tree "$path" || return 1
  done
}

cmd="${1:-all}"
shift || true
case "$cmd" in
  all) run_update; run_build all ;;
  update) run_update ;;
  build) run_build "${1:-all}" ;;
  clean) run_clean ;;
  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac
