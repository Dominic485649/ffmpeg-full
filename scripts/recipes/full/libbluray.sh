#!/usr/bin/env bash
# BD-J binds these functions through RegisterNatives. The bundled Windows JNI
# header otherwise exports every Java_* callback from our final shared image.
      local stage bld header
      stage="$(stage_src libbluray)" || return 1
      header="$stage/jni/win32/jni_md.h"
      [[ -f "$header" && ! -L "$header" ]] || return 1
      if grep -qxF '#define JNIEXPORT __declspec(dllexport)' "$header"; then
        sed -i 's/^#define JNIEXPORT __declspec(dllexport)$/#define JNIEXPORT/' "$header"
      fi
      grep -qxF '#define JNIEXPORT' "$header" &&
        grep -Fq -- '->RegisterNatives(' "$stage/src/libbluray/bdj/native/register_native.c" || {
          echo 'Review libbluray JNI registration before changing its export policy' >&2
          return 1
        }
      local -a args=(--cross-file "$BUILDROOT/mingw-cross.txt" --prefix "$PREFIX"
        --buildtype release --default-library=static -Doptimization=3
        -Denable_examples=false -Dbdj_jar=disabled -Denable_tools=false)
      bld="$(full_build_directory "$BUILDROOT/libbluray" "$stage" meson "${args[@]}")" || return 1
      if [[ -f "$bld/meson-private/coredata.dat" ]]; then
        args+=(--clearcache --reconfigure)
      fi
      meson setup "$bld" "$stage" "${args[@]}" || return 1
      meson compile -C "$bld" -j "$JOBS" || return 1
      meson install --no-rebuild -C "$bld"
