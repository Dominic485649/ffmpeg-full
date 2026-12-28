#!/usr/bin/env bash
# Full Windows build recipe, sourced inside run_stage().
      local stage bld
      stage="$(stage_src "libaom")" || return 1
      # MinGW GCC can emit aligned 256-bit argument stores on a 16-byte
      # Win64 stack. Keep the AVX2 HoG vectors inside their callers.
      if [[ "$TOOLCHAIN_FLAVOR" == gcc16-mingw ]]; then
        python3 -I - "$stage/av1/encoder/x86/intra_mode_search_avx2.c" <<'PYHOG' || return 1
from pathlib import Path
import sys

path = Path(sys.argv[1])
if path.is_symlink() or not path.is_file():
    raise SystemExit("Expected a regular staged libaom AVX2 source")
text = path.read_text()
patched = text
for name, attr in (("32", "inline"), ("64_slow", "AOM_NOINLINE"), ("highbd", "inline")):
    signature = f"__m256i get_8_hist_bin_idxs_{name}_avx2("
    old = f"static {attr} {signature}"
    new = f"static AOM_FORCE_INLINE {signature}"
    if text.count(signature) != 1 or text.count(old) + text.count(new) != 1:
        raise SystemExit(f"Review changed libaom AVX2 helper: {signature}")
    patched = patched.replace(old, new)
if patched != text:
    path.write_text(patched)
PYHOG
      fi
      local cmake_args=(
        -G Ninja
        -DCMAKE_SYSTEM_NAME=Windows
        -DCMAKE_SYSTEM_PROCESSOR=x86_64
        -DCMAKE_C_COMPILER="$CC"
        -DCMAKE_CXX_COMPILER="$CXX"
        -DCMAKE_RC_COMPILER="$WINDRES"
        -DCMAKE_AR="$AR"
        -DCMAKE_RANLIB="$RANLIB"
        -DCMAKE_BUILD_TYPE=Release
        -DCMAKE_INSTALL_PREFIX="$PREFIX"
        -DBUILD_SHARED_LIBS=OFF
        -DCONFIG_AV1_HIGHBITDEPTH=1
        -DCONFIG_AV1_ENCODER=1
        -DCONFIG_AV1_DECODER=0
        -DENABLE_APPS=OFF
        -DENABLE_EXAMPLES=OFF
        -DENABLE_TESTS=OFF
        -DENABLE_TOOLS=OFF
        -DENABLE_DOCS=OFF
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
      )
      bld="$(full_build_directory "$BUILDROOT/libaom" "$stage" cmake "${cmake_args[@]}")" || return 1
      cmake -S "$stage" -B "$bld" "${cmake_args[@]}"
      cmake --build "$bld" --parallel "$JOBS"
      cmake --install "$bld"
