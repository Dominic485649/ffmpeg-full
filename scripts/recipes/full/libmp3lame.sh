#!/usr/bin/env bash
# Full Windows build recipe, sourced inside run_stage().
      # FFmpeg handles MP3 decoding. LAME 4's decoder would require libmpg123.
      build_autotools libmp3lame --disable-frontend --disable-decoder --disable-nls
