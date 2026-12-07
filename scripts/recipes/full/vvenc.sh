#!/usr/bin/env bash
# Full Windows build recipe, sourced inside run_stage().
      build_cmake vvenc \
        -DVVENC_LIBRARY_ONLY=ON \
        -DVVENC_TOPLEVEL_OUTPUT_DIRS=OFF \
        -DVVENC_ENABLE_LINK_TIME_OPT=OFF \
        -DVVENC_ENABLE_WERROR=OFF
