"""Thin, cross-platform wrappers around the ffmpeg / ffprobe executables."""

from __future__ import annotations

import json
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path


class FFmpegError(Exception):
    pass


def find_tool(name: str) -> str:
    path = shutil.which(name)
    if not path:
        raise FFmpegError(
            f"'{name}' was not found on PATH.\n"
            "  Windows: winget install --id Gyan.FFmpeg   (then open a NEW terminal)\n"
            "  Linux:   sudo apt install ffmpeg"
        )
    return path


def _run(cmd: list[str], cwd: str | Path | None = None) -> subprocess.CompletedProcess:
    # Always decode as UTF-8: on Windows the default code page would choke on
    # non-ASCII file names and ffmpeg log output.
    return subprocess.run(
        cmd,
        cwd=cwd,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdin=subprocess.DEVNULL,
    )


def run_ffmpeg(args: list[str], loglevel: str = "error", cwd: str | Path | None = None):
    cmd = [find_tool("ffmpeg"), "-hide_banner", "-loglevel", loglevel, *args]
    proc = _run(cmd, cwd=cwd)
    if proc.returncode != 0:
        tail = "\n".join(proc.stderr.strip().splitlines()[-15:])
        raise FFmpegError(f"ffmpeg failed (exit {proc.returncode}):\n{tail}")
    return proc


@dataclass
class MediaInfo:
    duration: float
    width: int | None
    height: int | None
    fps: float | None
    has_audio: bool
    has_video: bool


def _parse_rate(rate: str | None) -> float | None:
    if not rate or rate in ("0/0", "0"):
        return None
    if "/" in rate:
        num, den = rate.split("/", 1)
        try:
            return float(num) / float(den) if float(den) else None
        except ValueError:
            return None
    try:
        return float(rate)
    except ValueError:
        return None


def probe(path: str | Path) -> MediaInfo:
    cmd = [find_tool("ffprobe"), "-v", "error", "-print_format", "json",
           "-show_format", "-show_streams", str(path)]
    proc = _run(cmd)
    if proc.returncode != 0:
        raise FFmpegError(f"ffprobe could not read {path}: {proc.stderr.strip()}")
    data = json.loads(proc.stdout or "{}")
    streams = data.get("streams", [])
    video = next((s for s in streams if s.get("codec_type") == "video"
                  and not (s.get("disposition") or {}).get("attached_pic")), None)
    audio = next((s for s in streams if s.get("codec_type") == "audio"), None)
    duration = float((data.get("format") or {}).get("duration") or 0.0)
    if not duration and video and video.get("duration"):
        duration = float(video["duration"])
    width = height = None
    if video:
        width, height = int(video["width"]), int(video["height"])
        rotation = _rotation(video)
        if rotation in (90, 270):
            width, height = height, width
    return MediaInfo(
        duration=duration,
        width=width,
        height=height,
        fps=_parse_rate(video.get("avg_frame_rate")) if video else None,
        has_audio=audio is not None,
        has_video=video is not None,
    )


def _rotation(stream: dict) -> int:
    rot = (stream.get("tags") or {}).get("rotate")
    for side in stream.get("side_data_list") or []:
        if "rotation" in side:
            rot = side["rotation"]
    try:
        return abs(int(float(rot))) % 360 if rot is not None else 0
    except ValueError:
        return 0
