"""Get word-level timestamps: from an existing transcript file or faster-whisper.

Supported transcript files (``--transcript``):

* ``.json`` - any of:
    - a list of words ``[{"word"|"text": str, "start": s, "end": s}, ...]``
    - ``{"words": [...]}`` (what this tool writes as ``transcript.words.json``)
    - Whisper / faster-whisper / WhisperX style ``{"segments": [{"start", "end",
      "text", "words": [...]?}]}``; segments without word timings are split
      into words with interpolated timings.
* ``.srt`` / ``.vtt`` - cue text is split into words and the cue's time span is
  shared across them proportionally to word length (approximate but good
  enough for captions and segmentation).
"""

from __future__ import annotations

import json
import re
from pathlib import Path

from clipper.models import Word


class TranscriptError(Exception):
    pass


class MissingDependencyError(Exception):
    pass


# --------------------------------------------------------------------------- #
# Timestamp helpers
# --------------------------------------------------------------------------- #

_TS_RE = re.compile(r"(?:(\d+):)?(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?")


def parse_timestamp(value: str) -> float:
    """Parse ``HH:MM:SS,mmm`` / ``HH:MM:SS.mmm`` / ``MM:SS.mmm`` to seconds."""
    m = _TS_RE.fullmatch(value.strip())
    if not m:
        raise TranscriptError(f"Bad timestamp: {value!r}")
    hours = int(m.group(1) or 0)
    minutes = int(m.group(2))
    seconds = int(m.group(3))
    frac = m.group(4) or "0"
    millis = int(frac.ljust(3, "0")[:3])
    return hours * 3600 + minutes * 60 + seconds + millis / 1000.0


def distribute_words(text: str, start: float, end: float) -> list[Word]:
    """Split ``text`` into words spread over [start, end] by character weight."""
    tokens = text.split()
    if not tokens:
        return []
    end = max(end, start + 0.01 * len(tokens))
    weights = [len(t) + 1 for t in tokens]  # +1 so short words still get time
    total = float(sum(weights))
    span = end - start
    words: list[Word] = []
    t = start
    for tok, w in zip(tokens, weights):
        dur = span * (w / total)
        words.append(Word(tok, round(t, 3), round(t + dur, 3)))
        t += dur
    return words


# --------------------------------------------------------------------------- #
# SRT / VTT
# --------------------------------------------------------------------------- #

_TAG_RE = re.compile(r"<[^>]*>|\{[^}]*\}")
_ARROW_RE = re.compile(r"^\s*(\S+)\s*-->\s*(\S+)")


def _clean_cue_text(lines: list[str]) -> str:
    text = " ".join(_TAG_RE.sub("", ln).strip() for ln in lines)
    text = text.replace("&nbsp;", " ").replace("&amp;", "&")
    text = text.replace("&lt;", "<").replace("&gt;", ">")
    # Drop speaker markers like ">> " and music notes, keep the words.
    text = re.sub(r"^\s*(>>|-)\s*", "", text)
    return re.sub(r"\s+", " ", text).strip()


def _parse_cues(raw: str) -> list[tuple[float, float, str]]:
    raw = raw.replace("\r\n", "\n").replace("\r", "\n").lstrip("﻿")
    cues: list[tuple[float, float, str]] = []
    for block in re.split(r"\n\s*\n", raw):
        lines = [ln for ln in block.split("\n") if ln.strip()]
        for i, ln in enumerate(lines):
            m = _ARROW_RE.match(ln)
            if m:
                start = parse_timestamp(m.group(1))
                end = parse_timestamp(m.group(2))
                text = _clean_cue_text(lines[i + 1:])
                if text:
                    cues.append((start, end, text))
                break
    return cues


def _dedupe_rolling(cues: list[tuple[float, float, str]]) -> list[tuple[float, float, str]]:
    """YouTube auto-captions repeat the previous line in each cue; strip that."""
    out: list[tuple[float, float, str]] = []
    prev = ""
    for start, end, text in cues:
        if end - start < 0.05:
            continue  # zero-length "snapshot" cues in auto-subs
        new = text
        if prev and text.startswith(prev):
            new = text[len(prev):].strip()
        if new:
            out.append((start, end, new))
        prev = text
    return out


def parse_subtitles(raw: str) -> list[Word]:
    words: list[Word] = []
    for start, end, text in _dedupe_rolling(_parse_cues(raw)):
        words.extend(distribute_words(text, start, end))
    return words


# --------------------------------------------------------------------------- #
# JSON
# --------------------------------------------------------------------------- #


def _word_from_obj(obj: dict) -> Word | None:
    text = obj.get("word", obj.get("text"))
    if text is None or obj.get("start") is None or obj.get("end") is None:
        return None
    text = str(text).strip()
    if not text:
        return None
    return Word(text, float(obj["start"]), float(obj["end"]))


def parse_json_transcript(data) -> list[Word]:
    if isinstance(data, dict) and "words" in data and isinstance(data["words"], list):
        items = data["words"]
        return [w for w in (_word_from_obj(o) for o in items) if w]
    if isinstance(data, list):
        return [w for w in (_word_from_obj(o) for o in data if isinstance(o, dict)) if w]
    if isinstance(data, dict) and isinstance(data.get("segments"), list):
        words: list[Word] = []
        for seg in data["segments"]:
            seg_words = [w for w in (_word_from_obj(o) for o in seg.get("words") or []) if w]
            if seg_words:
                words.extend(seg_words)
            elif seg.get("text"):
                words.extend(distribute_words(str(seg["text"]), float(seg["start"]), float(seg["end"])))
        return words
    raise TranscriptError("Unrecognised JSON transcript layout (expected words or segments).")


# --------------------------------------------------------------------------- #
# Public API
# --------------------------------------------------------------------------- #


def normalise_words(words: list[Word]) -> list[Word]:
    """Sort, drop empties and make timings monotonic/non-negative."""
    words = sorted((w for w in words if w.text.strip()), key=lambda w: (w.start, w.end))
    out: list[Word] = []
    for w in words:
        start = max(0.0, w.start)
        end = max(start, w.end)
        if out and start < out[-1].start:
            start = out[-1].start
        out.append(Word(w.text.strip(), start, end))
    return out


def load_transcript(path: str | Path) -> list[Word]:
    path = Path(path)
    if not path.is_file():
        raise TranscriptError(f"Transcript not found: {path}")
    raw = path.read_text(encoding="utf-8-sig", errors="replace")
    suffix = path.suffix.lower()
    if suffix == ".json":
        try:
            data = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise TranscriptError(f"Invalid JSON in {path}: {exc}") from exc
        words = parse_json_transcript(data)
    elif suffix in (".srt", ".vtt"):
        words = parse_subtitles(raw)
    else:
        raise TranscriptError(f"Unsupported transcript type {suffix!r} (use .srt, .vtt or .json)")
    words = normalise_words(words)
    if not words:
        raise TranscriptError(f"No words found in transcript {path}")
    return words


def save_words(words: list[Word], path: str | Path) -> None:
    payload = {"words": [{"word": w.text, "start": w.start, "end": w.end} for w in words]}
    Path(path).write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")


def transcribe(
    media: str | Path,
    model: str = "small",
    device: str = "auto",
    compute_type: str = "default",
    language: str | None = None,
    log=print,
) -> list[Word]:
    """Transcribe ``media`` with faster-whisper and return word timings."""
    try:
        from faster_whisper import WhisperModel  # type: ignore
    except ImportError as exc:
        raise MissingDependencyError(
            "faster-whisper is not installed. Install it with:\n"
            "    pip install faster-whisper\n"
            "or pass an existing transcript with --transcript file.srt/.vtt/.json"
        ) from exc

    if compute_type == "default":
        compute_type = "auto"
    try:
        return _run_whisper(WhisperModel, media, model, device, compute_type, language, log)
    except (RuntimeError, OSError, ValueError) as exc:
        # Typical on Windows: CUDA/cuDNN DLLs missing or GPU out of memory. These
        # can surface at load time or only once decoding starts.
        if device == "cpu":
            raise TranscriptError(f"Transcription failed: {exc}") from exc
        log(f"Whisper failed on device '{device}' ({exc}); retrying on CPU (int8).")
        try:
            return _run_whisper(WhisperModel, media, model, "cpu", "int8", language, log)
        except (RuntimeError, OSError, ValueError) as exc2:
            raise TranscriptError(f"Transcription failed: {exc2}") from exc2


def _run_whisper(WhisperModel, media, model, device, compute_type, language, log) -> list[Word]:
    log(f"Loading whisper model '{model}' (device={device}, compute={compute_type})...")
    wmodel = WhisperModel(model, device=device, compute_type=compute_type)
    segments, info = wmodel.transcribe(
        str(media),
        language=language or None,
        word_timestamps=True,
        vad_filter=True,
        beam_size=5,
    )
    log(f"Detected language: {info.language} ({info.language_probability:.0%}); "
        f"duration {info.duration:.0f}s")
    words: list[Word] = []
    last_report = 0.0
    for seg in segments:
        for w in seg.words or []:
            if w.word.strip():
                words.append(Word(w.word.strip(), float(w.start), float(w.end)))
        if info.duration and seg.end - last_report >= 60:
            last_report = seg.end
            log(f"  transcribed {seg.end:.0f}/{info.duration:.0f}s")
    words = normalise_words(words)
    if not words:
        raise TranscriptError("Whisper produced no words (is there speech in the audio?)")
    return words
