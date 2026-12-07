#!/usr/bin/env bash
# Full Windows build recipe, sourced inside run_stage().
      local stage bld
      stage="$(stage_src harfbuzz)" || return 1
      if [[ "$TOOLCHAIN_FLAVOR" == gcc16-mingw && "$LTO_ENABLE" == 1 ]]; then
        # GCC LTO requires the same COFF format for HarfBuzz and its callers.
        sed -Ei "/^[[:space:]]*'-Wa,-mbig-obj',?[[:space:]]*$/d" "$stage/meson.build" || return 1
      fi
      local -a meson_args=(
        --cross-file "$BUILDROOT/mingw-cross.txt"
        --prefix "$PREFIX"
        --buildtype release
        --default-library=static
        -Doptimization=3
        -Ddocs=disabled
        -Dtests=disabled
        -Dbenchmark=disabled
        -Dutilities=disabled
        -Dsubset=disabled
        -Draster=disabled
        -Dvector=disabled
        -Dgpu=disabled
        -Dgpu_demo=disabled
        -Dglib=disabled
        -Dgobject=disabled
        -Dcairo=disabled
        -Dicu=disabled
        -Dintrospection=disabled
        -Dfreetype=enabled
      )
      bld="$(full_build_directory "$BUILDROOT/harfbuzz" "$stage" meson "${meson_args[@]}")" || return 1
      local -a setup_opts=()
      if [[ -f "$bld/meson-private/coredata.dat" ]]; then setup_opts=(--clearcache --reconfigure); fi
      meson setup "${setup_opts[@]}" "$bld" "$stage" "${meson_args[@]}"
      meson compile -C "$bld" -j "$JOBS"
      meson install --no-rebuild -C "$bld"
