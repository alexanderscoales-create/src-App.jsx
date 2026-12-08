"""Audio analysis with ffmpeg: loudness over time and leading-silence detection."""

from __future__ import annotations

import bisect
import re
from dataclasses import dataclass, field
from pathlib import Path

from clipper.ffmpeg import FFmpegError, run_ffmpeg

_EBUR_RE = re.compile(r"t:\s*([\d.]+)\s+.*?M:\s*(-?[\d.]+|-inf|nan)")
_SIL_START_RE = re.compile(r"silence_start:\s*(-?[\d.]+)")
_SIL_END_RE = re.compile(r"silence_end:\s*(-?[\d.]+)")

SILENT_LUFS = -70.0


@dataclass
class LoudnessProfile:
    """Momentary loudness (LUFS, 400 ms window) sampled every 100 ms."""

    times: list[float] = field(default_factory=list)
    lufs: list[float] = field(default_factory=list)

    def __bool__(self) -> bool:
        return bool(self.times)

    def window(self, start: float, end: float) -> list[float]:
        lo = bisect.bisect_left(self.times, start)
        hi = bisect.bisect_right(self.times, end)
        return self.lufs[lo:hi]

    def speech_median(self) -> float:
        active = sorted(v for v in self.lufs if v > -50.0)
        if not active:
            return SILENT_LUFS
        return active[len(active) // 2]


def parse_ebur128(stderr: str) -> LoudnessProfile:
    prof = LoudnessProfile()
    for m in _EBUR_RE.finditer(stderr):
        t = float(m.group(1))
        raw = m.group(2)
        try:
            val = float(raw)
        except ValueError:
            val = SILENT_LUFS
        if val != val:  # NaN
            val = SILENT_LUFS
        prof.times.append(t)
        prof.lufs.append(max(SILENT_LUFS, val))
    return prof


def loudness_profile(media: str | Path) -> LoudnessProfile:
    """Run ffmpeg's ebur128 scanner over the whole file's audio."""
    args = ["-nostats", "-i", str(media), "-vn", "-sn", "-dn",
            "-af", "ebur128=peak=none:framelog=info", "-f", "null", "-"]
    try:
        result = run_ffmpeg(args, loglevel="info")
    except FFmpegError:
        # Very old ffmpeg builds lack framelog; they log frames by default.
        args[args.index("-af") + 1] = "ebur128=peak=none"
        result = run_ffmpeg(args, loglevel="info")
    return parse_ebur128(result.stderr)


def leading_silence(
    media: str | Path,
    start: float,
    probe_seconds: float = 3.0,
    noise_db: float = -35.0,
    min_silence: float = 0.15,
) -> float:
    """Seconds of silence at ``start`` in ``media`` (0 if speech starts at once)."""
    args = ["-nostats", "-ss", f"{start:.3f}", "-t", f"{probe_seconds:.3f}", "-i", str(media),
            "-vn", "-sn", "-dn", "-af", f"silencedetect=n={noise_db}dB:d={min_silence}",
            "-f", "null", "-"]
    try:
        stderr = run_ffmpeg(args, loglevel="info").stderr
    except FFmpegError:
        return 0.0
    starts = [float(x) for x in _SIL_START_RE.findall(stderr)]
    ends = [float(x) for x in _SIL_END_RE.findall(stderr)]
    if not starts or starts[0] > 0.05:
        return 0.0
    if not ends:
        return probe_seconds  # silent for the entire probe window
    return max(0.0, ends[0])
