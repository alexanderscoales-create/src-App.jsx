"""Render one clip to a 1080x1920 H.264/AAC MP4 with burned-in captions."""

from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass, field
from pathlib import Path

from clipper.ffmpeg import FFmpegError, MediaInfo, run_ffmpeg
from clipper.models import Word
from clipper.subtitles import CaptionStyle, build_ass, escape_filter_path, shift_words


@dataclass
class RenderOptions:
    layout: str = "blur"  # "blur" (fit + blurred background) or "crop" (centre crop)
    width: int = 1080
    height: int = 1920
    fps: int = 30
    crf: int = 20
    preset: str = "medium"
    audio_bitrate: str = "192k"
    target_lufs: float = -14.0
    true_peak: float = -1.5
    lra: float = 11.0
    two_pass_loudnorm: bool = True
    captions: bool = True
    hook_overlay: bool = True
    blur_strength: int = 12
    background_dim: float = 0.08
    style: CaptionStyle = field(default_factory=CaptionStyle)


def video_filter(opts: RenderOptions, ass_path: str | Path | None) -> str:
    """Filtergraph from input [0:v] to [v]."""
    w, h = opts.width, opts.height
    if opts.layout == "crop":
        graph = (
            f"[0:v]scale={w}:{h}:force_original_aspect_ratio=increase,"
            f"crop={w}:{h},setsar=1"
        )
    elif opts.layout == "blur":
        bw, bh = w // 4, h // 4
        r = max(1, min(opts.blur_strength, bw // 4 - 1))
        graph = (
            "[0:v]split=2[bg][fg];"
            f"[bg]scale={bw}:{bh}:force_original_aspect_ratio=increase,crop={bw}:{bh},"
            f"boxblur=luma_radius={r}:luma_power=2,scale={w}:{h},setsar=1,"
            f"eq=brightness={-abs(opts.background_dim):.3f}[bgb];"
            f"[fg]scale={w}:{h}:force_original_aspect_ratio=decrease:force_divisible_by=2,"
            "setsar=1[fgs];"
            "[bgb][fgs]overlay=(W-w)/2:(H-h)/2"
        )
    else:
        raise ValueError(f"Unknown layout {opts.layout!r} (use 'blur' or 'crop')")
    graph += f",fps={opts.fps}"
    if ass_path is not None:
        graph += f",ass={escape_filter_path(ass_path)}"
    graph += ",format=yuv420p[v]"
    return graph


_JSON_RE = re.compile(r"\{[^{}]*\"input_i\"[^{}]*\}", re.S)


def measure_loudness(source: str | Path, start: float, duration: float, opts: RenderOptions) -> dict | None:
    """First loudnorm pass: measure the clip's loudness stats."""
    args = ["-nostats", "-ss", f"{start:.3f}", "-t", f"{duration:.3f}", "-i", str(source),
            "-vn", "-sn", "-dn", "-map", "0:a:0",
            "-af", f"loudnorm=I={opts.target_lufs}:TP={opts.true_peak}:LRA={opts.lra}:print_format=json",
            "-f", "null", "-"]
    try:
        stderr = run_ffmpeg(args, loglevel="info").stderr
    except FFmpegError:
        return None
    matches = _JSON_RE.findall(stderr)
    if not matches:
        return None
    try:
        stats = json.loads(matches[-1])
        float(stats["input_i"])
    except (ValueError, KeyError):
        return None
    if stats["input_i"] in ("-inf", "inf") or float(stats["input_i"]) < -60:
        return None  # silence: nothing to normalise
    return stats


def audio_filter(opts: RenderOptions, stats: dict | None, input_label: str = "0:a:0") -> str:
    base = f"loudnorm=I={opts.target_lufs}:TP={opts.true_peak}:LRA={opts.lra}"
    if stats:
        base += (
            f":measured_I={stats['input_i']}:measured_TP={stats['input_tp']}"
            f":measured_LRA={stats['input_lra']}:measured_thresh={stats['input_thresh']}"
            f":offset={stats['target_offset']}:linear=true"
        )
    return f"[{input_label}]{base},aresample=48000[a]"


def render_clip(
    source: str | Path,
    info: MediaInfo,
    start: float,
    end: float,
    words: list[Word],
    out_path: str | Path,
    opts: RenderOptions,
    hook_text: str | None = None,
    work_dir: str | Path | None = None,
) -> Path:
    """Cut [start, end] from ``source`` and render it vertical with captions.

    ``words`` are absolute (source) timestamps; they are re-based to the clip.
    """
    if not info.has_video:
        raise FFmpegError(f"{source} has no video stream")
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    work_dir = Path(work_dir or out_path.parent)
    work_dir.mkdir(parents=True, exist_ok=True)
    duration = max(0.1, end - start)

    ass_path = None
    if opts.captions or (opts.hook_overlay and hook_text):
        rel_words = shift_words(words, start, duration)
        ass_text = build_ass(
            rel_words, duration, opts.style,
            hook_text=hook_text if opts.hook_overlay else None,
            captions=opts.captions, width=opts.width, height=opts.height,
        )
        ass_path = work_dir / (out_path.stem + ".ass")
        ass_path.write_text(ass_text, encoding="utf-8")

    graph = video_filter(opts, ass_path.resolve() if ass_path else None)

    args = ["-y", "-nostdin", "-ss", f"{start:.3f}", "-t", f"{duration:.3f}", "-i", str(source)]
    if info.has_audio:
        stats = measure_loudness(source, start, duration, opts) if opts.two_pass_loudnorm else None
        graph += ";" + audio_filter(opts, stats)
        audio_map = "[a]"
    else:
        # Platforms dislike video without an audio track: add silence.
        args += ["-f", "lavfi", "-t", f"{duration:.3f}", "-i", "anullsrc=r=48000:cl=stereo"]
        audio_map = "1:a:0"

    tmp_path = out_path.with_name(out_path.stem + ".partial" + out_path.suffix)
    args += [
        "-filter_complex", graph,
        "-map", "[v]", "-map", audio_map,
        "-c:v", "libx264", "-preset", opts.preset, "-crf", str(opts.crf),
        "-profile:v", "high", "-pix_fmt", "yuv420p", "-r", str(opts.fps),
        "-g", str(opts.fps * 2), "-c:a", "aac", "-b:a", opts.audio_bitrate,
        "-ar", "48000", "-ac", "2", "-movflags", "+faststart",
        "-t", f"{duration:.3f}", str(tmp_path),
    ]
    try:
        run_ffmpeg(args)
    except FFmpegError:
        if tmp_path.exists():
            tmp_path.unlink()
        raise
    os.replace(tmp_path, out_path)
    return out_path
