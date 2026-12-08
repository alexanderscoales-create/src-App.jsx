import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from clipper.models import Word  # noqa: E402

HAVE_FFMPEG = bool(shutil.which("ffmpeg") and shutil.which("ffprobe"))
needs_ffmpeg = pytest.mark.skipif(not HAVE_FFMPEG, reason="ffmpeg/ffprobe not on PATH")

SENTENCES = [
    "Welcome back to the channel everyone.",
    "Today we are talking about saving money.",
    "Why do most people never build any savings at all?",
    "The answer is simpler than you think.",
    "It comes down to three habits you can start tomorrow.",
    "First, pay yourself before you pay anything else.",
    "Second, automate every transfer so you never have to decide.",
    "Third, stop checking your balance every single day.",
    "and that is basically the whole system.",
    "Here's the secret nobody tells you about compound interest.",
    "It is boring for ten years and then it is incredible.",
    "Most people quit in year two.",
    "Do not be most people.",
    "Thanks for watching and see you next time.",
]


def make_words(sentences=SENTENCES, start=0.5, wps=2.8, sentence_gap=0.45, long_pause_after=None):
    """Synthetic word timings: constant speech rate, small gaps between sentences."""
    words = []
    t = start
    per = 1.0 / wps
    for si, s in enumerate(sentences):
        for tok in s.split():
            words.append(Word(tok, round(t, 3), round(t + per * 0.85, 3)))
            t += per
        t += sentence_gap
        if long_pause_after is not None and si == long_pause_after:
            t += 3.0
    return words


def write_words_json(words, path: Path):
    path.write_text(json.dumps({"words": [{"word": w.text, "start": w.start, "end": w.end}
                                          for w in words]}), encoding="utf-8")


def make_test_video(path: Path, duration: float = 75.0, size: str = "1280x720", audio: bool = True):
    """testsrc2 video + sine tone that gets louder between 30s and 45s."""
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
           "-f", "lavfi", "-i", f"testsrc2=size={size}:rate=30:duration={duration}"]
    if audio:
        cmd += ["-f", "lavfi", "-i", f"sine=frequency=300:sample_rate=48000:duration={duration}",
                "-af", "volume='if(between(t,30,45),0.9,0.15)':eval=frame"]
    cmd += ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
    if audio:
        cmd += ["-c:a", "aac", "-shortest"]
    cmd.append(str(path))
    subprocess.run(cmd, check=True)
    return path


def ffprobe_json(path: Path) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_streams",
                          "-show_format", str(path)], check=True, capture_output=True, text=True)
    return json.loads(out.stdout)
