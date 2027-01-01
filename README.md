# FFmpeg Full · Windows x64

面向视频转码、字幕渲染、音频处理和画质评估的 Windows x64 FFmpeg 构建，提供丰富的软件编解码器与 NVIDIA、Intel、AMD 硬件处理接口。

**Full 包含 `ffmpeg.exe`、`ffprobe.exe`、`ffplay.exe` 和七个 FFmpeg DLL。**

[下载 Release](https://github.com/Dominic485649/ffmpeg-full/releases) · [NVENC Lite](https://github.com/Dominic485649/ffmpeg-nvenc-lite) · [QSV Lite](https://github.com/Dominic485649/ffmpeg-qsv-lite)

## 版本选择

| 版本 | 主要用途 | 程序组成 |
|---|---|---|
| **Full（本仓库）** | 软件编码、硬件转码、字幕、图像、音频、网络与 VMAF | 三个 EXE + 七个 DLL |
| [NVENC Lite](https://github.com/Dominic485649/ffmpeg-nvenc-lite) | NVIDIA HEVC/AV1 编码、NVDEC 与 CUDA 滤镜 | 单个 `ffmpeg.exe` |
| [QSV Lite](https://github.com/Dominic485649/ffmpeg-qsv-lite) | Intel HEVC/AV1 编码、QSV 滤镜与现代 D3D 硬解 | 单个 `ffmpeg.exe` |

## 主要功能

| 类别 | 提供的能力 |
|---|---|
| 软件视频编码 | x264 **8-bit**、x265 **10-bit**、libaom AV1 **8/10/12-bit**、SVT-AV1 **8/10-bit**、VVenC H.266/VVC **10-bit**（`libvvenc`） |
| 视频解码 | FFmpeg 原生常用解码器，包含原生 VVC、VP3/VP4、VP8/VP9、`avs` / `cavs`（AVS1）；libvpx 支持透明 WebM 与高位深 VP9 解码 |
| NVIDIA | H.264/HEVC/AV1 NVENC、NVDEC、CUDA；`scale_cuda`、`yadif_cuda`、`bwdif_cuda`、`overlay_cuda` 等滤镜 |
| Intel | oneVPL/QSV 编解码；`vpp_qsv`、`scale_qsv`、去隔行、叠加与拼接滤镜 |
| AMD / Windows 图形接口 | HEVC/AV1 AMF 编码、AMF 解码；`vpp_amf`、`sr_amf`、`frc_amf`、`vqe_amf` 等滤镜；现代 D3D11/D3D12 设备和硬解路径 |
| 图像与色彩 | PNG/APNG、有损/无损/透明/动画 WebP、AVIF、JPEG 2000、JPEG XR 解码（`.jxr`、`.wdp`、`.hdp`）；libplacebo、Vulkan、zimg、LCMS/ICC |
| 字体与字幕 | libass、FreeType、HarfBuzz、FriBidi、Fontconfig；`subtitles`、`drawtext` |
| 画质评估 | CPU `libvmaf`，内置 **17 个官方模型**；PSNR、SSIM、XPSNR 等 |
| 音频 | 原生 AAC（含 NMR 参数）、libopus、MP3、FLAC、Ogg/Opus；SoXR 重采样、Rubber Band 变速变调 |
| 空间音频处理 | libmysofa / `sofalizer`，读取 SOFA HRTF 并用于双耳渲染 |
| 输入与网络 | AviSynth、常用封装；HTTP(S)、RTMP(S)、SRT、RIST、SFTP、ZMQ 等协议 |
| 元数据与比特流处理 | HEVC HDR Vivid T.35 元数据解析、上游 Dolby Vision 相关解析、`dovi_rpu` / `dovi_split` |

默认 CUDA 滤镜以 **Turing（`sm_75`，包括 RTX 20 系）及更新架构**为目标。当前 NVENC SDK 13.1 要求 NVIDIA 驱动 610 或更新；CUDA 滤镜还需要驱动能够即时编译构建所含的 PTX。硬件功能由具体 GPU、驱动和素材格式决定，AV1 硬件编码需要具备相应编码器的型号。上述范围基于构建配置和官方文档，未对所有型号进行 GPU 实测；显式覆盖 `CUDA_ARCH` 或更新工具链后，以实际产物的配置与 PTX 为准。Full 的软件处理不需要 NVIDIA 显卡。

## 下载与安装

**安装器会先清空目标目录内的全部文件和子目录，失败不回滚。请使用 FFmpeg 专用目录，提前移走需要保留的文件。**

1. 在 [Releases](https://github.com/Dominic485649/ffmpeg-full/releases) 选择版本并查看该版本说明。
2. 使用该版本提供的 `*-setup.exe` 时，可运行 7-Zip SFX 安装器，选择有写入权限的目录，并决定是否加入**当前用户 PATH**。
3. 便携使用时，可用 7-Zip 提取整套 EXE/DLL，并按需手动设置 PATH。
4. 请将三个程序和七个带主版本号的 FFmpeg DLL 放在同一个目录，升级时整套替换。
5. PATH 设置完成后，重新打开终端。

运行环境为 **64 位 Windows**，CPU 须满足 **x86-64-v3（含 AVX2 等指令）**。硬件加速需要相应 GPU 与驱动，libplacebo 需要可用的 Vulkan 驱动；Vulkan loader 使用系统/显卡驱动提供的 `vulkan-1.dll`。

以下示例假定 `ffmpeg.exe` 已加入 PATH，也可使用完整路径。

```bash
ffmpeg.exe -version
```

查询实际编码器、滤镜和协议：

```bash
ffmpeg.exe -encoders
```

```bash
ffmpeg.exe -filters
```

```bash
ffmpeg.exe -protocols
```

## CPU VMAF

内置 **17 个官方模型**，可直接通过模型名称调用：

| 分组 | 模型名称 |
|---|---|
| 默认 SDR | `vmaf_v0.6.1` |
| SDR v1 | `vmaf_v1.0.16_3d0h`、`vmaf_v1.0.16_3d0h_2160`、`vmaf_v1.0.16_5d0h`、`vmaf_v1.0.16_1d5h_2160` |
| SDR v1 / HFR | `vmaf_v1.0.16_hfr_3d0h`、`vmaf_v1.0.16_hfr_3d0h_2160`、`vmaf_v1.0.16_hfr_5d0h`、`vmaf_v1.0.16_hfr_1d5h_2160` |
| HDR v1 | `hdr_vmaf_v1.1.8_3d0h`、`hdr_vmaf_v1.1.8_3d0h_2160`、`hdr_vmaf_v1.1.8_5d0h`、`hdr_vmaf_v1.1.8_1d5h_2160` |
| HDR v1 / HFR | `hdr_vmaf_v1.1.8_hfr_3d0h`、`hdr_vmaf_v1.1.8_hfr_3d0h_2160`、`hdr_vmaf_v1.1.8_hfr_5d0h`、`hdr_vmaf_v1.1.8_hfr_1d5h_2160` |

默认模型为 `vmaf_v0.6.1`。v1、HDR 与 HFR 模型通过 `model=version=...` 显式选择；按内容帧率、显示分辨率和观看条件选用对应模型。

`libvmaf` 使用 CPU 软件帧。使用硬件解码时，先按输入位深正确下载硬件帧。比较顺序为**失真视频在前、参考视频在后**，两路画面、帧、尺寸与时间戳需要对齐。

### SDR v1 评分

```bash
ffmpeg.exe -i distorted.mkv -i reference.mkv -filter_complex "[0:v]setpts=PTS-STARTPTS[dist];[1:v]setpts=PTS-STARTPTS[ref];[dist][ref]libvmaf=model=version=vmaf_v1.0.16_3d0h:log_fmt=json:log_path=vmaf.json" -an -f null -
```

### HDR10 / PQ 评分

HDR 评分使用官方 HDR v1 模型，色彩协商和元数据传递遵循上游 FFmpeg。

两路输入都需要完整、正确的 **range / primaries / transfer / matrix** 标签。下面示例用于已经正确标记的 BT.2020、SMPTE ST 2084（PQ）、BT.2020 non-constant-luminance 10-bit HDR10 素材：

```bash
ffmpeg.exe -i distorted-hdr10.mkv -i reference-hdr10.mkv -filter_complex "[0:v]format=yuv420p10le,setpts=PTS-STARTPTS[dist];[1:v]format=yuv420p10le,setpts=PTS-STARTPTS[ref];[dist][ref]libvmaf=model=version=hdr_vmaf_v1.1.8_3d0h:log_fmt=json:log_path=hdr-vmaf.json" -an -f null -
```

16-bit 平面素材可使用对应的 `yuv420p16le` 路径。评分时应保持素材真实的像素含义与色彩标签；`setparams` 用于设置标签，实际色彩转换应使用相应转换滤镜。

## 从源码构建

三个仓库均提供 Full、NVENC Lite、QSV Lite 和 NMR 四套编译脚本。以下命令使用本仓库的默认配置。也可运行 `./ffmpeg.sh <full|nvenc|qsv|nmr> build` 选择其他配置。默认并发取自可用 CPU 核心数，可通过 `JOBS` 和 `FFMPEG_JOBS` 调整。

在 Linux/WSL2 中交叉编译 Windows x64 程序。完整构建集合包括根 `ffmpeg.sh`、`scripts/`、`shared-patches/` 与 `build-manifests/write_manifest.py`，应保持配套使用。

准备工具链与构建工具（安装/更新阶段会联网，部分操作需要提权）。构建环境需有带 NVPTX 后端的 Linux/WSL 原生 Clang 和 CUDA 头文件（可由 CUDA Toolkit 提供），用于编译 CUDA 滤镜设备代码；Windows 目标 C/C++ 组件使用 LLVM-MinGW：

```bash
./ffmpeg.sh tool
```

更新本配置的依赖源码：

```bash
./ffmpeg.sh update
```

使用现有源码构建：

```bash
./ffmpeg.sh build
```

目标 C/C++ 组件与 FFmpeg 默认采用 **ThinLTO**。可通过 `JOBS` 与 `FFMPEG_JOBS` 调整构建并发。设置 `FFBUILD_COMPILE_ONLY=1` 可仅编译并检查配置与文件，不运行 FFmpeg 或功能用例；产物保存在 `build/compile-only-full.*`，不作为已验收发行产物。

工具链已就绪时，`TOOLCHAIN_REFRESH=0` 可用于在 `tool` 阶段复用现有工具。不带参数或使用 `all` 的完整流程为 `tool → update → build`。

| 用途 | 默认路径 |
|---|---|
| 依赖源码 | `sources/` |
| 依赖安装前缀 | `bin/` |
| 构建与内容缓存 | `build/` |
| 运行文件 | `full/` |

在其他依赖已准备好的环境中，选择性构建 x265 与 FFmpeg：

```bash
./ffmpeg.sh build --only x265,ffmpeg
```

`--only` 运行显式列出的阶段。常规构建可通过完整 `build` 自动核验各阶段缓存。缓存依据源码、配置、工具链、依赖和产物内容判定，构建清单记录实际提交、参数及文件哈希。

FFmpeg、[x265](https://github.com/Multicorewareinc/x265)、VVenC 和 VMAF 跟踪官方 `master`，SVT-AV1 和 libaom 跟踪官方 `main`。其他依赖优先使用上游最新兼容稳定版，包括 [x264 stable](https://code.videolan.org/videolan/x264/-/tree/stable)。稳定版超过 12 个月且主分支近 6 个月有代码提交时才切换。SDL 保持 SDL2 接口。单独执行 `build` 使用本地源码。

LAME 使用[官方 SVN 发行标签](https://svn.code.sf.net/p/lame/svn/tags/)，构建清单中的 Git 提交是对应 SVN 修订的本地快照。JPEG XR 的原始上游已停止维护，例外使用已验证的本地 jxrlib 提交 `91ce33207ad2e7f8961e4fba5268f9ac8af8dc69`。首次构建请将 `FFBUILD_SOURCE_DIR_JXRLIB` 指向该提交的干净检出。缺少该源码或校验不符时更新停止。

`./ffmpeg.sh build full` 默认在固定目录更新构建缓存。配置、工具链和依赖兼容时复用对象文件，需要重编时只重建带有归属记录的固定工作目录。请把本地修改放在源码检出中，避免直接编辑缓存。原有的历史工作目录会保留。

Full 使用 FFmpeg 上游的共享库布局，分别生成 avcodec、avdevice、avfilter、avformat、avutil、swresample 和 swscale。Shaderc 静态链接。GCC 版还静态链接 libstdc++、libgcc 和 winpthread，无需单独分发这三个运行库。

### 使用 GCC 16 交叉编译 Full

在 x86_64 Ubuntu 或 WSL 中运行以下命令安装或更新项目内的 GCC 16 工具链。

```bash
./ffmpeg.sh tool gcc16
```

脚本读取 Homebrew 发布的 Linux x86_64 MinGW-w64 包，校验 SHA-256，并通过 Windows x64 UCRT 和 GCC LTO 链接测试后启用新版本。安装目录为 `toolchains/gcc16-mingw/`，活动版本由其中的 `current` 链接指向。设置 `TOOLCHAIN_REFRESH=0` 可离线复用已安装版本。

通过 `TOOLCHAIN_FLAVOR=gcc16-mingw` 为 Full 显式选择 GCC 16。该配置要求开启 GCC LTO，CUDA 内核由原生 Clang 编译。默认的 LLVM-MinGW 配置提供 Windows CFG，GCC 16 配置目前未启用 CFG。

```bash
TOOLCHAIN_FLAVOR=gcc16-mingw FFBUILD_COMPILE_ONLY=1 ./ffmpeg.sh build
```

## FFmpegFreeUI 预设

若 Release 附带 JSON，可作为 [FFmpegFreeUI](https://github.com/Lake1059/FFmpegFreeUI) v6 用户预设放入 `Preset_v6\User`。预设作为可选独立附件提供，使用前请确认编码器、滤镜与本机路径匹配。

## 验证与许可证

各版标签下的 `versions.json` 记录编译器、源码提交和程序 SHA-256。[Release](https://github.com/Dominic485649/ffmpeg-full/releases) 提供安装器、预设和校验值。

自有脚本与文档采用 [MIT License](https://github.com/Dominic485649/ffmpeg-full/blob/main/LICENSE)。Full 启用 GPL 和 version 3 并包含 x264/x265，按此构建配置，FFmpeg 预期许可证标识为 **`GPL version 3 or later`**。此预期不代表构建已完成或功能已验证，实际产物以相应构建清单和验收结果为准。FFmpeg、外部库、驱动与安装器组件适用各自许可证，使用与分发仍须自行确认并履行相应许可及适用的专利义务。JPEG XR 参考库的许可及版权见 [第三方声明](THIRD_PARTY_NOTICES.md)。
