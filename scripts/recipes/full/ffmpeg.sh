#!/usr/bin/env bash
# Full Windows build recipe, sourced inside run_stage().
      # Run the same idempotent normalization used before Full cache lookups.
      full_normalize_pkgconfig

      local ff_stage
      ff_stage="$(stage_src "ffmpeg-source")"
      grep -Fq 'dst->color = color_map(src);' "$ff_stage/libavfilter/vf_libvmaf.c" || {
        echo 'Full HDR-VMAF requires FFmpeg upstream color metadata support; update FFmpeg sources' >&2
        return 1
      }
      "$ROOT/shared-patches/apply-ffmpeg-patches.sh" "$ff_stage" full
      local jxr_patch="$FULL_RECIPES_DIR/libjxr-decoder.patch" jxr_decoder="$ff_stage/libavcodec/libjxrdec.c"
      if ! git -C "$ff_stage" apply --reverse --check "$jxr_patch" 2>/dev/null; then
        git -C "$ff_stage" apply --check "$jxr_patch"
        git -C "$ff_stage" apply "$jxr_patch"
      fi
      [[ ! -L "$jxr_decoder" ]] || { echo "Refusing a symlink JPEG XR decoder" >&2; return 1; }
      if ! cmp -s "$FULL_RECIPES_DIR/libjxrdec.c" "$jxr_decoder"; then
        cp -- "$FULL_RECIPES_DIR/libjxrdec.c" "$jxr_decoder"
      fi
      python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" amf "$ff_stage" || return 1
      python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" ffmpeg-source "$ff_stage" || return 1
      python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" x264 "$ff_stage" || return 1
      python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" x265 "$ff_stage" || return 1
      # The upstream VVenC callback sends warnings to stdout even when that
      # stream carries muxed data. Keep diagnostics on FFmpeg's logging path.
      local vvenc_wrapper="$ff_stage/libavcodec/libvvenc.c"
      [[ -f "$vvenc_wrapper" && ! -L "$vvenc_wrapper" ]] || return 1
      if grep -Fq 'vfprintf(level == 1 ? stderr : stdout, fmt, args);' "$vvenc_wrapper"; then
        sed -i 's/vfprintf(level == 1 ? stderr : stdout, fmt, args);/av_vlog(NULL, level == VVENC_ERROR ? AV_LOG_ERROR : level == VVENC_WARNING ? AV_LOG_WARNING : AV_LOG_INFO, fmt, args);/' "$vvenc_wrapper"
      fi
      if grep -wq stdout "$vvenc_wrapper"; then
        echo 'Review VVenC logging before using stdout for encoded data' >&2
        return 1
      fi
      patch_ffmpeg_libplacebo_vulkan_import "$ff_stage"
      patch_ffmpeg_cxx_runtime "$ff_stage"
      pushd "$ff_stage" >/dev/null || return 1
      # The Full cache wrapper selects a new staged tree when dependency,
      # toolchain or patch compatibility changes. Source-only compatible
      # updates keep configure's unchanged output and make's object cache.

      # 前置依赖校验
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists ffnvcodec || {
        echo "缺少 ffnvcodec，请先编译 nv-codec-headers 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists SvtAv1Enc || {
        echo "缺少 SvtAv1Enc，请先编译 svtav1 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --static --exists libvvenc || {
        echo "缺少 libvvenc，请先编译 vvenc 阶段" >&2
        return 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists x264 || {
        echo "缺少 x264，请先编译 x264 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists x265 || {
        echo "缺少 x265，请先编译 x265 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists libvmaf || {
        echo "缺少 vmaf，请先编译 vmaf 阶段"
        exit 1
      }
      [[ -f "$PREFIX/include/libvmaf/picture.h" ]] &&
        grep -Fq 'VmafColor color;' "$PREFIX/include/libvmaf/picture.h" || {
          echo "Full HDR-VMAF requires rebuilding the vmaf stage with the upstream color API and zimg" >&2
          exit 1
        }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists sdl2 || {
        echo "缺少 sdl2，请先编译 sdl2 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists libxml-2.0 || {
        echo "缺少 libxml2，请先编译 libxml2 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists soxr || {
        echo "缺少 soxr，请先编译 libsoxr 阶段"
        exit 1
      }
      "$PKG_CONFIG" --static --exists libjxr || {
        echo "缺少 libjxr，请先编译 jxrlib 阶段" >&2
        return 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists aom || {
        echo "缺少 aom，请先编译 libaom 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists vpx || {
        echo "缺少 vpx，请先编译 libvpx 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists libopenjp2 || {
        echo "缺少 openjpeg，请先编译 libopenjpeg 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists srt || {
        echo "缺少 srt，请先编译 libsrt 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists librist || {
        echo "缺少 rist，请先编译 librist 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists libbluray || {
        echo "缺少 libbluray，请先编译 libbluray 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists lcms2 || {
        echo "缺少 lcms2，请先编译 lcms2 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists rubberband || {
        echo "缺少 rubberband，请先编译 librubberband 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists vidstab || {
        echo "缺少 vidstab，请先编译 libvidstab 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists vulkan || {
        echo "缺少 vulkan.pc，请先编译 vulkan-headers 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists shaderc || {
        echo "缺少 shaderc，请先编译 libshaderc 阶段"
        exit 1
      }
      PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists libplacebo || {
        echo "缺少 libplacebo，请先编译 libplacebo 阶段"
        exit 1
      }
      local required_pc
      for required_pc in \
        libssh libmysofa dvdread dvdnav libchromaprint libzmq; do
        PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" "$PKG_CONFIG" --exists "$required_pc" || {
          echo "缺少 pkg-config 依赖: $required_pc"
          exit 1
        }
      done
      [[ -f "$PREFIX/lib/libsnappy.a" || -f "$PREFIX/lib/libsnappy_static.a" ]] || {
        echo "缺少静态 libsnappy"
        exit 1
      }
      [[ -f "$PREFIX/lib/libiconv.a" ]] || {
        echo "缺少静态 libiconv"
        exit 1
      }
      [[ -f "$PREFIX/include/AMF/core/Version.h" ]] || {
        echo "缺少 AMF 头文件，请先编译 amf 阶段"
        exit 1
      }
      [[ -f "$PREFIX/include/avisynth/avisynth_c.h" && -f "$PREFIX/include/avisynth/avs/version.h" ]] || {
        echo "缺少 AviSynth 头文件，请先编译 avisynth 阶段"
        exit 1
      }

      local extra_cflags="-I$PREFIX/include"
      local extra_ldflags="-L$PREFIX/lib $LDFLAGS"
      # Subtitle character conversion must not rely on removed codecs pulling iconv in.
      local extra_libs="$TOOLCHAIN_EXTRA_LIBS -lvulkan-1 -liconv"
      if [[ "$TOOLCHAIN_FLAVOR" == "llvm-mingw" ]]; then
        # ponytail: librist uses mingw clock_gettime inline, which resolves to winpthread clock_gettime64.
        extra_libs+=" -lpthread"
      fi
      # Use the static shader compiler for both libplacebo and ffplay.
      [[ -s "$PREFIX/lib/libshaderc_combined.a" ]] &&
        "$PKG_CONFIG" --static --libs shaderc | grep -w -- '-lshaderc_combined' >/dev/null || {
          echo 'Rebuild libshaderc with the static combined library' >&2
          return 1
        }
      local cuda_flags=()

      if [[ "$CUDA_ENABLE" == "1" ]]; then
        setup_cuda
        extra_cflags+=" -I$CUDA_HOME/include -I$CUDA_HOME/targets/x86_64-linux/include"
        cuda_flags=(
          --enable-cuda
          --enable-cuda-llvm
          --disable-cuda-nvcc
          --nvcc="$CUDA_CLANG"
          --nvccflags="--cuda-gpu-arch=$CUDA_ARCH $CUDA_CLANG_FLAGS"
        )
      fi

      local lto_flags=()
      if [[ "$LTO_ENABLE" == "1" ]]; then
        lto_flags=(--enable-lto=thin)
        if [[ "$TOOLCHAIN_FLAVOR" == gcc16-mingw ]]; then lto_flags=(--enable-lto=auto); fi
      fi
      local -a nm_flags=()
      if [[ "$TOOLCHAIN_FLAVOR" == gcc16-mingw ]]; then
        local gcc_nm
        gcc_nm="$(canonical_tool "$TARGET-gcc-nm")" || return 1
        nm_flags=(--nm="$gcc_nm")
      fi

      local policy_flags_text
      policy_flags_text="$(python3 -I "$SCRIPT_DIR/../lib/feature_policy.py" ffmpeg-full-flags "$ff_stage")" || return 1
      local -a policy_flags=()
      mapfile -t policy_flags <<< "$policy_flags_text"
      ensure_host_glslc
      local host_glslc="$HOST_TOOLS/bin/glslc"
      [[ -x "$host_glslc" ]] || { echo "缺少 WSL 原生 glslc，请先编译 libshaderc 阶段" >&2; exit 1; }
      # 使用原生 C++ 链接驱动，保留 C++ 运行时与现有链接保护参数。

      ./configure \
        --prefix="$PREFIX" \
        --bindir="$PREFIX/bin" \
        --arch=x86_64 \
        --target-os=mingw32 \
        --cross-prefix="$TARGET-" \
        --enable-cross-compile \
        --cc="$CC" \
        --cxx="$CXX" \
        --ld="$CXX" \
        --ar="$AR" \
        --ranlib="$RANLIB" \
        "${nm_flags[@]}" \
        --pkg-config="$PKG_CONFIG" \
        --pkg-config-flags=--static \
        --optflags="$CFLAGS" \
        --extra-cflags="$extra_cflags" \
        --extra-cxxflags="$CXXFLAGS" \
        --extra-ldflags="$extra_ldflags" \
        --extra-libs="$extra_libs" \
        --disable-autodetect \
        --enable-gpl \
        --enable-version3 \
        --disable-nonfree \
        --disable-libfdk-aac \
        --disable-libfdk-xhe-aac \
        --enable-w32threads \
        --disable-pthreads \
        --disable-static \
        --enable-shared \
        --disable-debug \
        --disable-doc \
        --enable-ffplay \
        --enable-sdl2 \
        --enable-ffprobe \
        --enable-ffmpeg \
        --enable-ffnvcodec \
        --disable-cuvid \
        --disable-decoder=libdavs2 \
        --disable-decoder=libuavs3d \
        --disable-encoder=libxavs \
        --disable-encoder=libxavs2 \
        --enable-nvenc \
        --enable-nvdec \
        --enable-libopus \
        --enable-libass \
        --enable-libfreetype \
        --enable-libharfbuzz \
        --enable-libfontconfig \
        --enable-libfribidi \
        --enable-libzimg \
        --enable-libwebp \
        --enable-libjxr \
        --enable-decoder=libjxr \
        --enable-libdav1d \
        --enable-libsvtav1 \
        --enable-libvpl \
        --enable-libx264 \
        --enable-libx265 \
        --enable-libvmaf \
        --enable-schannel \
        --enable-d3d11va \
        --enable-d3d12va \
        --enable-mediafoundation \
        --enable-amf \
        --enable-avisynth \
        --enable-vulkan \
        --enable-vulkan-static \
        --glslc="$host_glslc" \
        --enable-libplacebo \
        --enable-zlib \
        --enable-bzlib \
        --enable-lzma \
        --enable-libxml2 \
        --enable-libmp3lame \
        --enable-libsoxr \
        --enable-libaom \
        --enable-libvvenc \
        --enable-libvpx \
        --enable-libopenjpeg \
        --enable-libsrt \
        --enable-librist \
        --enable-libbluray \
        --enable-lcms2 \
        --enable-librubberband \
        --enable-libvidstab \
        --enable-libssh \
        --enable-libsnappy \
        --enable-libmysofa \
        --enable-libdvdread \
        --enable-libdvdnav \
        --enable-chromaprint \
        --enable-libzmq \
        --enable-iconv \
        "${lto_flags[@]}" \
        "${cuda_flags[@]}" \
        --enable-encoder=wrapped_avframe \
        --enable-encoder=h264_nvenc \
        --enable-encoder=hevc_nvenc \
        --enable-encoder=av1_nvenc \
        --enable-encoder=hevc_qsv \
        --enable-encoder=av1_qsv \
        --enable-encoder=h264_qsv \
        --enable-encoder=libx264 \
        --enable-encoder=libx265 \
        --enable-encoder=libvvenc \
        --enable-encoder=libmp3lame \
        --enable-encoder=aac \
        "${policy_flags[@]}"

      verify_full_ffmpeg_config ffbuild/config.mak "$ff_stage"
      if ! grep -qx 'HAVE_LIBVMAF_PICTURE_CONVERT=yes' ffbuild/config.mak; then
        echo 'Upstream VMAF color support was not enabled; rebuild libvmaf with conversion support' >&2
        return 1
      fi
      # Use import archives only for FFmpeg's own shared libraries. Let the
      # C++ driver place its static runtime after the objects, including LTO.
      sed -i -E '/^EXTRALIBS[^=]*=/s/-(lstdc\+\+|lgcc_s)([[:space:]]|$)/ /g' ffbuild/config.mak || return 1
      printf '\nLD_LIB=-l:lib%%.dll.a\nLDFLAGS+=-static\n' >> ffbuild/config.mak || return 1
      make -j"$FFMPEG_JOBS" || return 1
      local payload_root payload executable
      if [[ "$FFBUILD_COMPILE_ONLY" == 1 ]]; then
        payload_root="$(mktemp -d "$BUILDROOT/compile-only-full.XXXXXXXX")" || return 1
      else
        payload_root="$(mktemp -d "$BUILDROOT/.full-output.XXXXXXXX")" || return 1
      fi
      payload="$payload_root/full"
      mkdir "$payload" || return 1
      local file
      for file in ffmpeg.exe ffprobe.exe ffplay.exe libav*/av*-[0-9]*.dll libsw*/sw*-[0-9]*.dll; do
        "$STRIP" -o "$payload/${file##*/}" "$file" || return 1
      done
      full_verify_shared_runtime "$payload" || return 1
      if [[ "$FFBUILD_COMPILE_ONLY" == 1 ]]; then
        if [[ "$CUDA_ENABLE" == 1 ]]; then
          grep -Fxq "NVCC=$CUDA_CLANG" ffbuild/config.mak || { echo 'Unexpected CUDA device compiler' >&2; return 1; }
          grep -Fq -- "--cuda-gpu-arch=$CUDA_ARCH" ffbuild/config.mak || { echo 'CUDA architecture missing from config' >&2; return 1; }
          [[ -s libavfilter/vf_scale_cuda.ptx.o ]] || { echo 'CUDA scale PTX object missing' >&2; return 1; }
        fi
        cp -p ffbuild/config.mak ffbuild/config.log config.h "$payload_root/" || return 1
        full_write_compile_only_record "$payload_root" "$ff_stage" || return 1
        popd >/dev/null || return 1
        return 0
      fi
      local banner
      for executable in ffmpeg ffprobe ffplay; do
        banner="$("$payload/$executable.exe" -version)" || return 1
        [[ "$banner" == "$executable version "* ]] || { echo "Wrong CLI entry: $executable" >&2; return 1; }
      done
      local jxr_decoders jxr_encoders
      jxr_decoders="$("$payload/ffmpeg.exe" -hide_banner -decoders)"
      jxr_encoders="$("$payload/ffmpeg.exe" -hide_banner -encoders)"
      if ! grep -Eq '[[:space:]]libjxr[[:space:]]' <<<"$jxr_decoders" ||
          grep -Eq '[[:space:]](libjxr|jpegxr|jxr)[[:space:]]' <<<"$jxr_encoders"; then
        echo 'JPEG XR decoder-only registration check failed' >&2
        return 1
      fi
      # Windows capability lists end in CRLF, including the last pixel format.
      IFS=$' \t\r\n' verify_encoder_bitdepths "$payload/ffmpeg.exe"
      verify_dolby_vision_support "$payload/ffmpeg.exe"
      verify_vmaf "$payload/ffmpeg.exe"

      # Install known payload files (optional backups), then atomically publish the
      # exact successful artifact allowlist. Publishing must use this manifest,
      # not glob the preserved user/old files in full/. No HDR runtime success
      # is implied: the explicit tests/windows/validate-hdr-vmaf.py is separate.
      # Obtain the VMAF tree associated with verified successful installed
      # outputs. Never create/restage a dependency here or label old binaries
      # with a canonical HEAD that may have advanced since their build.
      local vmaf_stage
      vmaf_stage="$(full_verified_stage_source vmaf)" || {
        echo "Cannot certify the installed VMAF source; rebuild the Full vmaf stage first" >&2
        exit 1
      }
      python3 -I - "$payload" "$ROOT/full" "$ROOT/logs/full-output-backups" "$ff_stage" "$vmaf_stage" "$FULL_RECIPES_DIR" <<'PYFULLINSTALL'
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

payload, output, backup_root, ffmpeg_source, vmaf_source = map(Path, sys.argv[1:6])
sys.path.insert(0, sys.argv[6])
from full_runtime import DLL, check_runtime


def source_commit(source, label):
    # Do not let Git discover an unrelated parent repository when staged
    # metadata is missing, or certify a caller-supplied abbreviated hash.
    if source.is_symlink() or not source.is_dir() or not (source / ".git").exists():
        raise SystemExit(f"Cannot read {label} staged Git commit: {source}")
    try:
        top = subprocess.run(["git", "-C", str(source), "rev-parse", "--show-toplevel"],
                             check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.strip()
        commit = subprocess.run(["git", "-C", str(source), "rev-parse", "--verify", "HEAD^{commit}"],
                                check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.strip()
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Cannot read {label} staged Git commit: {source}") from error
    if not top or Path(top).resolve() != source.resolve() or not re.fullmatch(r"(?:[0-9a-f]{40}|[0-9a-f]{64})", commit):
        raise SystemExit(f"Invalid {label} staged Git commit or repository root: {source}")
    return commit


# Resolve both actual staged HEADs before mkdir, backups or any output writes.
# The VMAF directory is provided by the driver's verified successful-install
# lookup, not a guessed _src path or an updated-but-not-built canonical HEAD.
ffmpeg_commit = source_commit(ffmpeg_source, "FFmpeg")
vmaf_commit = source_commit(vmaf_source, "VMAF")
manifest_name = ".ffbuild-artifacts.json"
if output.is_symlink() or (output / manifest_name).is_symlink():
    raise SystemExit("Refusing a symlink Full output directory or artifact manifest")
files = sorted(payload.iterdir(), key=lambda path: path.name.casefold())
if not files or any(path.is_symlink() or not path.is_file() or path.stat().st_size <= 0 or
                    not re.fullmatch(r"[A-Za-z0-9_.+-]+\.(?:exe|dll)", path.name, re.I) for path in files):
    raise SystemExit("Full payload must contain only nonempty regular top-level EXE/DLL files with safe basenames")
if len({path.name.casefold() for path in files}) != len(files):
    raise SystemExit("Full payload has case-insensitive filename collisions")
check_runtime(path.name for path in files)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


records = [dict(path=path.name, sha256=digest(path), size=path.stat().st_size) for path in files]
output.mkdir(parents=True, exist_ok=True)
existing = {}
for path in output.iterdir():
    existing.setdefault(path.name.casefold(), []).append(path.name)
names = [path.name for path in files] + [manifest_name]
# Only retire previously certified libraries with unchanged contents.
obsolete = []
previous = output / manifest_name
if previous.is_file():
    try:
        old = json.loads(previous.read_text(encoding="utf-8"))
    except (UnicodeError, json.JSONDecodeError):
        old = {}
    if isinstance(old, dict) and old.get("schema") == 1 and old.get("variant") == "full":
        for item in old["artifacts"]:
            name = item["path"]
            if name in names or not (name == "libffmpeg.dll" or DLL.fullmatch(name)):
                continue
            path = output / name
            if path.is_file() and not path.is_symlink() and digest(path) == item["sha256"]:
                obsolete.append(name)
for name in names + obsolete:
    target = output / name
    if target.is_symlink() or (target.exists() and not target.is_file()):
        raise SystemExit(f"Refusing a non-regular Full output target: {target}")
    if existing.get(name.casefold(), [name]) != [name]:
        raise SystemExit(f"Resolve the case-insensitive Full output collision first: {name}")

backup = None
if os.environ.get("FFBUILD_BACKUP_PRODUCTS", "1") != "0":
    backup_root.mkdir(parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix="run-", dir=backup_root))
pending = Path(tempfile.mkdtemp(prefix=".full-install-", dir=output.parent))
installed = []
retired = []
try:
    # Prepare and verify every new file before replacing the first old one.
    for source, record in zip(files, records):
        shutil.copy2(source, pending / source.name)
        if digest(pending / source.name) != record["sha256"]:
            raise RuntimeError(f"Payload changed while staging: {source}")
    (pending / manifest_name).write_text(json.dumps(
        dict(schema=1, variant="full", artifacts=records,
             ffmpeg_commit=ffmpeg_commit, vmaf_commit=vmaf_commit), indent=2) + "\n", encoding="utf-8")
    if backup is not None:
        for name in names + obsolete:
            if (output / name).exists():
                shutil.copy2(output / name, backup / name)
    # Never leave an old completion certificate over partly replaced binaries.
    (output / manifest_name).unlink(missing_ok=True)
    for name in obsolete:
        os.replace(output / name, pending / name)
        retired.append(name)
    for name in names:  # The manifest is intentionally last.
        os.replace(pending / name, output / name)
        installed.append(name)
except BaseException:
    for name in retired:
        os.replace(pending / name, output / name)
    if backup is not None:
        for name in reversed(installed):
            if (backup / name).exists():
                shutil.copy2(backup / name, pending / name)
                os.replace(pending / name, output / name)
            else:
                (output / name).unlink(missing_ok=True)
        if (backup / manifest_name).exists():
            shutil.copy2(backup / manifest_name, output / manifest_name)
    else:
        (output / manifest_name).unlink(missing_ok=True)
    print(f"Full output update failed; backups={backup}, pending={pending}", file=sys.stderr)
    raise
else:
    for name in retired:
        (pending / name).unlink()
    pending.rmdir()
    print(f"Full output manifest: {output / manifest_name}; previous files: {backup}")
PYFULLINSTALL
      ffbuild_remove_generated_tree "$payload_root" || return 1
      popd >/dev/null || return 1
