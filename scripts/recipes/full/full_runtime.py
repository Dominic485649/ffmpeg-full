"""Shared filename contract for Full build, packaging and deployment."""
import re

PROGRAMS = ("ffmpeg.exe", "ffprobe.exe", "ffplay.exe")
LIBRARIES = ("avcodec", "avdevice", "avfilter", "avformat", "avutil", "swresample", "swscale")
DLL = re.compile(r"(" + "|".join(LIBRARIES) + r")-[0-9]+\.dll")


def check_runtime(names):
    names = list(names)
    libraries = {m[1] for name in names if (m := DLL.fullmatch(name))}
    if (len(names) != len(PROGRAMS) + len(LIBRARIES) or
            not set(PROGRAMS).issubset(names) or libraries != set(LIBRARIES)):
        raise ValueError("Full requires three programs and one versioned DLL per FFmpeg library")


def runtime_files(directory):
    files = sorted(p for p in directory.iterdir() if p.name in PROGRAMS or DLL.fullmatch(p.name))
    check_runtime(p.name for p in files)
    return files
