#!/usr/bin/env bash
# Shared workspace paths and safety checks. Sourcing this file never changes files.

FFBUILD_CODE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="${ROOT:-$FFBUILD_CODE_ROOT}"
ROOT="$(cd "$ROOT" && pwd)"
SOURCE_ROOT="${SOURCE_ROOT:-$ROOT/sources}"
[[ "$SOURCE_ROOT" == /* ]] || SOURCE_ROOT="$ROOT/$SOURCE_ROOT"

ffbuild_source_dir() {
  local name="${1:?source name required}" candidate override_var override
  [[ "$name" =~ ^[[:alnum:]][[:alnum:]_.+-]*$ ]] || {
    echo "无效源码名称: $name" >&2
    return 1
  }
  override_var="FFBUILD_SOURCE_DIR_${name^^}"
  override_var="${override_var//[-.+]/_}"
  override="${!override_var:-}"
  if [[ -n "$override" ]]; then
    [[ "$override" == /* ]] || override="$ROOT/$override"
    printf '%s\n' "$override"
    return 0
  fi
  # Prefer the organized layout. The legacy fallback also supports external workspaces.
  for candidate in "$SOURCE_ROOT/$name" "$ROOT/$name"; do
    if [[ -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  # New clones always belong in SOURCE_ROOT, never in the project root.
  printf '%s\n' "$SOURCE_ROOT/$name"
}

ffbuild_verify_source_clean() {
  local repo_dir="${1:?source directory required}" status top
  [[ -e "$repo_dir/.git" ]] || {
    echo "无效的 Git 源码仓库: $repo_dir；不会自动删除或重克隆" >&2
    return 1
  }
  top="$(git -C "$repo_dir" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [[ "$(realpath -- "$top")" == "$(realpath -- "$repo_dir")" ]] || {
    echo "路径不是独立源码仓库: $repo_dir" >&2
    return 1
  }
  status="$(GIT_OPTIONAL_LOCKS=0 git -c core.fsmonitor=false -C "$repo_dir" status --porcelain --untracked-files=normal)" || return 1
  if [[ -n "$status" ]]; then
    echo "源码仓库有本地修改，停止更新以保护现场: $repo_dir" >&2
    printf '%s\n' "$status" >&2
    return 1
  fi
}

ffbuild__paths_overlap() {
  [[ "$1" == "$2" || "$1" == "$2/"* || "$2" == "$1/"* ]]
}

ffbuild_assert_generated_path() {
  local raw="${1:-}" path root code_root base protected candidate
  [[ -n "$raw" ]] || { echo '拒绝清理空路径' >&2; return 1; }
  path="$(realpath -m -- "$raw")" || return 1
  root="$(realpath -m -- "$ROOT")" || return 1
  code_root="$(realpath -m -- "$FFBUILD_CODE_ROOT")" || return 1
  case "$path" in
    /|/home|/root|/tmp|/var|/var/tmp|/usr|/usr/local|/opt|/etc|/bin|/sbin|/lib|/lib64|/boot|/dev|/proc|/sys|/run|/mnt|/media|"${HOME:-/nonexistent}")
      echo "拒绝清理系统或用户根目录: $path" >&2
      return 1 ;;
  esac
  # ROOT and SOURCE_ROOT overrides must not unprotect the actual code checkout,
  # the default sources directory, or a legacy flat-layout source repository.
  for base in "$root" "$code_root"; do
    for protected in "$base" "$base/full" "$base/nvenc" "$base/qsv" "$base/nmr"; do
      if [[ "$path" == "$protected" || "$protected" == "$path/"* ]]; then
        echo "拒绝清理项目或兼容入口目录: $path" >&2
        return 1
      fi
    done
    for protected in "$base/sources" "$base/.git" "$base/.claude" "$base/.github" \
      "$base/scripts" "$base/tools" "$base/toolchains" "$base/shared-patches" \
      "$base/packaging" "$base/tests" "$base/docs" "$base/archive" "$base/build-manifests"; do
      protected="$(realpath -m -- "$protected")" || return 1
      if ffbuild__paths_overlap "$path" "$protected"; then
        echo "拒绝清理持久源码、工具或记录: $path" >&2
        return 1
      fi
    done
    for candidate in "$base"/*; do
      [[ -e "$candidate/.git" || -L "$candidate/.git" ]] || continue
      protected="$(realpath -m -- "$candidate")" || return 1
      if ffbuild__paths_overlap "$path" "$protected"; then
        echo "拒绝清理原始 Git 源码仓库: $path" >&2
        return 1
      fi
    done
  done
  protected="$(realpath -m -- "$SOURCE_ROOT")" || return 1
  if ffbuild__paths_overlap "$path" "$protected"; then
    echo "拒绝清理自定义源码目录: $path" >&2
    return 1
  fi
  local override_var override
  for override_var in ${!FFBUILD_SOURCE_DIR_@}; do
    override="${!override_var:-}"
    [[ -n "$override" ]] || continue
    [[ "$override" == /* ]] || override="$root/$override"
    protected="$(realpath -m -- "$override")" || return 1
    if ffbuild__paths_overlap "$path" "$protected"; then
      echo "拒绝清理单库源码覆盖路径: $path" >&2
      return 1
    fi
  done
  return 0
}

ffbuild_assert_generated_directory() {
  local path="${1:?generated directory required}"
  ffbuild_assert_generated_path "$path" || return 1
  if [[ -e "$path" && ! -d "$path" ]]; then
    echo "拒绝将文件当作构建目录清理: $path" >&2
    return 1
  fi
  if [[ -e "$path/.git" ]]; then
    echo "拒绝清理独立 Git 源码仓库: $path" >&2
    return 1
  fi
}

ffbuild_assert_staging_path() {
  local buildroot="${1:?build root required}" stage="${2:?staging path required}" src="${3:-}"
  local build_path staging_root stage_path src_path metadata
  ffbuild_assert_generated_directory "$buildroot" || return 1
  build_path="$(realpath -m -- "$buildroot")" || return 1
  staging_root="$(realpath -m -- "$buildroot/_src")" || return 1
  stage_path="$(realpath -m -- "$stage")" || return 1
  [[ "$staging_root" == "$build_path/"* && "$stage_path" == "$staging_root/"* ]] || {
    echo "构建副本必须位于当前 BUILDROOT/_src 内: $stage" >&2
    return 1
  }
  ffbuild_assert_generated_path "$staging_root" || return 1
  ffbuild_assert_generated_path "$stage_path" || return 1
  [[ ! -e "$buildroot/_src/.git" && ! -L "$buildroot/_src/.git" ]] || {
    echo "构建副本容器不能是源码仓库: $buildroot/_src" >&2
    return 1
  }
  if [[ -n "$src" ]]; then
    src_path="$(realpath -m -- "$src")" || return 1
    if ffbuild__paths_overlap "$stage_path" "$src_path"; then
      echo "构建副本与原始源码路径重叠: $stage" >&2
      return 1
    fi
  fi
  if [[ -e "$stage/.git" || -L "$stage/.git" ]]; then
    metadata="$(realpath -m -- "$stage/.git")" || return 1
    [[ -d "$stage/.git" && "$metadata" == "$stage_path/"* ]] || {
      echo "构建副本不能引用外部 Git 元数据: $stage/.git" >&2
      return 1
    }
  fi
  return 0
}

ffbuild_remove_generated_tree() {
  local path="${1:?generated directory required}"
  ffbuild_assert_generated_directory "$path" || return 1
  rm -rf -- "$path"
}

# Git 源码库 URL 映射
declare -gA URLS=(
  [ffmpeg-source]="https://git.ffmpeg.org/ffmpeg.git"
  [nv-codec-headers]="https://github.com/FFmpeg/nv-codec-headers.git"
  [amf]="https://github.com/GPUOpen-LibrariesAndSDKs/AMF.git"
  [opus]="https://github.com/xiph/opus.git"
  [libwebp]="https://chromium.googlesource.com/webm/libwebp"
  [zimg]="https://github.com/sekrit-twc/zimg.git"
  [freetype]="https://gitlab.freedesktop.org/freetype/freetype.git"
  [harfbuzz]="https://github.com/harfbuzz/harfbuzz.git"
  [fribidi]="https://github.com/fribidi/fribidi.git"
  [libass]="https://github.com/libass/libass.git"
  [fontconfig]="https://gitlab.freedesktop.org/fontconfig/fontconfig.git"
  [jxrlib]="local:verified-jxrlib"
  [expat]="https://github.com/libexpat/libexpat.git"
  [dav1d]="https://code.videolan.org/videolan/dav1d.git"
  [svtav1]="https://github.com/AOMediaCodec/SVT-AV1"
  [vvenc]="https://github.com/fraunhoferhhi/vvenc.git"
  [libvpl]="https://github.com/intel/libvpl.git"
  [x264]="https://code.videolan.org/videolan/x264.git"
  [x265]="https://github.com/Multicorewareinc/x265.git"
  [vmaf]="https://github.com/Netflix/vmaf.git"
  [sdl2]="https://github.com/libsdl-org/SDL.git"
  [zlib]="https://github.com/madler/zlib.git"
  [bzip2]="https://sourceware.org/git/bzip2.git"
  [lzma]="https://github.com/tukaani-project/xz.git"

  [libxml2]="https://gitlab.gnome.org/GNOME/libxml2.git"
  [libmp3lame]="https://svn.code.sf.net/p/lame/svn/tags"
  [libsoxr]="https://git.code.sf.net/p/soxr/code"
  [libaom]="https://aomedia.googlesource.com/aom"
  [libvpx]="https://chromium.googlesource.com/webm/libvpx"
  [libopenjpeg]="https://github.com/uclouvain/openjpeg.git"
  [libsrt]="https://github.com/Haivision/srt.git"
  [librist]="https://code.videolan.org/rist/librist.git"
  [libbluray]="https://code.videolan.org/videolan/libbluray.git"
  [lcms2]="https://github.com/mm2/Little-CMS.git"
  [librubberband]="https://github.com/breakfastquay/rubberband.git"
  [libvidstab]="https://github.com/georgmartius/vid.stab.git"
  [libshaderc]="https://github.com/google/shaderc.git"
  [libplacebo]="https://code.videolan.org/videolan/libplacebo.git"
  [vulkan-headers]="https://github.com/KhronosGroup/Vulkan-Headers.git"
  [mbedtls]="https://github.com/Mbed-TLS/mbedtls.git"
  [avisynth]="https://github.com/AviSynth/AviSynthPlus.git"
  [libssh]="https://git.libssh.org/projects/libssh.git"
  [libiconv]="https://git.savannah.gnu.org/git/libiconv.git"
  [libpng]="https://github.com/pnggroup/libpng.git"
  [libsnappy]="https://github.com/google/snappy.git"
  [libmysofa]="https://github.com/hoene/libmysofa.git"
  [libdvdread]="https://code.videolan.org/videolan/libdvdread.git"
  [libdvdnav]="https://code.videolan.org/videolan/libdvdnav.git"
  [chromaprint]="https://github.com/acoustid/chromaprint.git"
  [libzmq]="https://github.com/zeromq/libzmq.git"
)

# Git 源码版本 Tag 匹配正则
declare -gA TAG_REGEX=(
  [ffmpeg-source]='master'
  [nv-codec-headers]='^n[0-9]+(\.[0-9]+)*$'
  [amf]='^v[0-9]+(\.[0-9]+)*$'
  [opus]='^v?[0-9]+(\.[0-9]+)*$'
  [libwebp]='^v[0-9]+(\.[0-9]+)*$'
  [zimg]='^release-[0-9]+(\.[0-9]+)*$'
  [freetype]='^(VER-[0-9]+(-[0-9]+)+|freetype-[0-9]+(\.[0-9]+)*)$'
  [harfbuzz]='^v?[0-9]+(\.[0-9]+)*$'
  [fribidi]='^v?[0-9]+(\.[0-9]+)*$'
  [libass]='^v?[0-9]+(\.[0-9]+)*$'
  [fontconfig]='^[0-9]+(\.[0-9]+)*$'
  [jxrlib]='91ce33207ad2e7f8961e4fba5268f9ac8af8dc69'
  [expat]='^R_[0-9]+(_[0-9]+)+$'
  [dav1d]='^[0-9]+(\.[0-9]+)*$'
  [svtav1]='main'
  [vvenc]='master'
  [libvpl]='^v2\.[0-9]+(\.[0-9]+)*$'
  [x264]='stable'
  [x265]='master'
  [vmaf]='master'
  [sdl2]='^release-2\.[0-9]+(\.[0-9]+)*$'
  [zlib]='^v[0-9]+(\.[0-9]+)*$'
  [bzip2]='^bzip2-[0-9]+(\.[0-9]+)*$'
  [lzma]='^v[0-9]+(\.[0-9]+)*$'

  [libxml2]='^v[0-9]+(\.[0-9]+)*$'
  [libmp3lame]='^lame[0-9]+(_[0-9]+)+$'
  [libsoxr]='^v?[0-9]+(\.[0-9]+)*$'
  [libaom]='main'
  [libvpx]='^v[0-9]+(\.[0-9]+)*$'
  [libopenjpeg]='^v[0-9]+(\.[0-9]+)*$'
  [libsrt]='^v[0-9]+(\.[0-9]+)*$'
  [librist]='^v[0-9]+(\.[0-9]+)*$'
  [libbluray]='^[0-9]+(\.[0-9]+)*$'
  [lcms2]='^lcms[0-9]+(\.[0-9]+)*$'
  [librubberband]='^v?[0-9]+(\.[0-9]+)*$'
  [libvidstab]='^v?[0-9]+(\.[0-9]+)*$'
  [libshaderc]='^v[0-9]+\.[0-9]+$'
  [libplacebo]='^v[0-9]+(\.[0-9]+)*$'
  [vulkan-headers]='^v[0-9]+(\.[0-9]+)*$'
  [mbedtls]='^v3\.[0-9]+(\.[0-9]+)*$'
  [avisynth]='^v[0-9]+(\.[0-9]+)*$'
  [libssh]='^(libssh-)?v?[0-9]+(\.[0-9]+)+$'
  [libiconv]='^v[0-9]+(\.[0-9]+)+$'
  [libpng]='^v?1\.[0-9]+\.[0-9]+$'
  [libsnappy]='^[0-9]+(\.[0-9]+)+$'
  [libmysofa]='^v?[0-9]+(\.[0-9]+)+$'
  [libdvdread]='^v?[0-9]+(\.[0-9]+)+$'
  [libdvdnav]='^v?[0-9]+(\.[0-9]+)+$'
  [chromaprint]='^v?[0-9]+(\.[0-9]+)+$'
  [libzmq]='^v[0-9]+(\.[0-9]+)+$'
)

# Use calendar months, clamping the day at month end. A release's annotated
# tag date takes precedence over the date of its underlying commit.
ffbuild_active_head() {
  local name="$1" repo="$2" stable="$3" url="${URLS[$1]}"
  local dates release cutoff recent refs branch tip changed
  dates="$(python3 -I - <<'PY'
import calendar, datetime
now = datetime.datetime.now(datetime.timezone.utc)
for months in (12, 6):
    year, month = divmod(now.year * 12 + now.month - 1 - months, 12)
    day = min(now.day, calendar.monthrange(year, month+1)[1])
    print(int(now.replace(year=year, month=month+1, day=day).timestamp()), end=' ')
PY
)" || return 1
  read -r cutoff recent <<< "$dates"
  release="$(git -C "$repo" for-each-ref --format='%(creatordate:unix)' "$stable" 2>/dev/null)" || return 1
  [[ -n "$release" ]] || release="$(git -C "$repo" log -1 --format=%ct "$stable")" || return 1
  [[ "$release" =~ ^[0-9]+$ ]] || return 1
  (( release < cutoff )) || return 0
  refs="$(git_retry git -c http.version=HTTP/1.1 ls-remote --symref "$url" HEAD refs/heads/SDL2)" || return 1
  branch="$(awk '/^ref: refs\/heads\// {sub("refs/heads/", "", $2); print $2}' <<< "$refs")"
  tip="$(awk '$2=="HEAD" {print $1}' <<< "$refs")"
  if [[ "$name" == sdl2 ]]; then
    branch=SDL2
    tip="$(awk '$2=="refs/heads/SDL2" {print $1}' <<< "$refs")"
  fi
  [[ "$branch" == main || "$branch" == master || "$name:$branch" == sdl2:SDL2 ]] || return 0
  [[ "$tip" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
  if ! git -C "$repo" cat-file -e "$tip^{commit}" 2>/dev/null; then
    git_retry git -c http.version=HTTP/1.1 -C "$repo" fetch --no-tags --no-write-fetch-head \
      --no-recurse-submodules --refmap= "$url" "$tip" || return 1
  fi
  changed="$(git -C "$repo" log -1 --format=%H --since="@$recent" --no-merges "$stable..$tip" -- \
    '*.c' '*.cc' '*.cpp' '*.h' '*.hpp' '*.asm' '*.S' '*.rs' '*.m' '*.mm' '*.inl')" || return 1
  if [[ -n "$changed" ]]; then
    # DVD-Audio development can require a libdvdread API not yet released.
    # Keep the newest compatible pair without silently building a subproject.
    if [[ "$name" == libdvdnav ]]; then
      local reader have need
      reader="$(ffbuild_source_dir libdvdread)" || return 1
      have="$(git -C "$reader" show HEAD:meson.build | sed -nE "s/^[[:space:]]*version: '([0-9.]+)',.*/\\1/p")" || return 1
      need="$(git -C "$repo" show "$tip:meson.build" | sed -nE "s/.*dependency\\('dvdread', version: '>=([0-9.]+)'.*/\\1/p")" || return 1
      [[ "$have" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$need" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
        echo 'Cannot verify libdvdnav/libdvdread compatibility' >&2; return 1;
      }
      if ! dpkg --compare-versions "$have" ge "$need"; then
        echo "libdvdnav $branch needs dvdread >= $need, selected $have. Keeping $stable." >&2
        return 0
      fi
    fi
    echo "$name: $stable older than 12 months, recent code $changed on $branch, selecting $tip" >&2
    printf '%s\t%s\n' "$branch" "$tip"
  fi
}
