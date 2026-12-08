"""Build ASS subtitle files (karaoke captions + hook overlay) and escape paths
for ffmpeg's ``ass`` filter.

Escaping background: an ffmpeg filtergraph has two levels of quoting.
Inside a filter's option list ``:`` separates options and ``\\`` / ``'`` are
special; in the graph itself ``[ ] , ; ' \\`` are special. A Windows path like
``C:\\Users\\Me\\clip.ass`` breaks both levels (the drive colon looks like an
option separator and backslashes are escape characters) - the classic
"Unable to open C" error. ``escape_filter_path`` converts to forward slashes
and escapes for both levels so any path works.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path, PureWindowsPath

from clipper.models import Word

# --------------------------------------------------------------------------- #
# Path escaping
# --------------------------------------------------------------------------- #

_LEVEL1 = re.compile(r"([\\':])")
_LEVEL2 = re.compile(r"([\\'\[\],;])")


def to_ffmpeg_path(path: str | Path) -> str:
    """Normalise a (possibly Windows) path to forward slashes."""
    s = str(path)
    if "\\" in s:
        s = PureWindowsPath(s).as_posix()
    return s


def escape_filter_path(path: str | Path) -> str:
    """Escape a file path for use as an option value inside -vf/-filter_complex."""
    s = to_ffmpeg_path(path)
    s = _LEVEL1.sub(r"\\\1", s)  # option-value level
    s = _LEVEL2.sub(r"\\\1", s)  # filtergraph level
    return s


# --------------------------------------------------------------------------- #
# ASS helpers
# --------------------------------------------------------------------------- #


def ass_time(seconds: float) -> str:
    """ASS timestamp ``H:MM:SS.cc`` (centiseconds)."""
    cs = int(round(max(0.0, seconds) * 100))
    h, rem = divmod(cs, 360000)
    m, rem = divmod(rem, 6000)
    s, cs = divmod(rem, 100)
    return f"{h}:{m:02d}:{s:02d}.{cs:02d}"


def ass_escape(text: str) -> str:
    """Make arbitrary text safe inside an ASS Dialogue line."""
    text = text.replace("\\", "/").replace("{", "(").replace("}", ")")
    return re.sub(r"[\r\n]+", " ", text)


def ass_color(rgb_hex: str, alpha: int = 0) -> str:
    """'#RRGGBB' -> '&HAABBGGRR' (ASS uses BGR order and inverted alpha)."""
    h = rgb_hex.lstrip("#")
    if len(h) != 6 or not re.fullmatch(r"[0-9a-fA-F]{6}", h):
        raise ValueError(f"Bad colour {rgb_hex!r}; use #RRGGBB")
    r, g, b = h[0:2], h[2:4], h[4:6]
    return f"&H{alpha:02X}{b}{g}{r}".upper()


@dataclass
class CaptionStyle:
    font: str = "Arial"
    font_size: int = 80
    primary: str = "#FFFFFF"
    highlight: str = "#FFE000"
    outline_color: str = "#000000"
    outline: int = 6
    shadow: int = 2
    bold: bool = True
    uppercase: bool = True
    # Captions sit at ~68% of frame height: clear of TikTok/Shorts/Reels bottom
    # UI (description, buttons) and the right-hand action column.
    margin_v: int = 600
    margin_lr: int = 80
    max_words: int = 3
    max_chars: int = 16
    highlight_scale: int = 112
    hook_font_size: int = 68
    hook_margin_v: int = 300
    hook_box_color: str = "#000000"
    hook_text_color: str = "#FFFFFF"
    hook_duration: float = 3.0


def _header(style: CaptionStyle, width: int, height: int) -> str:
    bold = -1 if style.bold else 0
    primary = ass_color(style.primary)
    outline = ass_color(style.outline_color)
    shadow = ass_color("#000000", alpha=0x60)
    hook_text = ass_color(style.hook_text_color)
    hook_box = ass_color(style.hook_box_color, alpha=0x40)
    return (
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        f"PlayResX: {width}\n"
        f"PlayResY: {height}\n"
        "WrapStyle: 0\n"
        "ScaledBorderAndShadow: yes\n"
        "YCbCr Matrix: TV.709\n"
        "\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, "
        "BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, "
        "BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        f"Style: Caption,{style.font},{style.font_size},{primary},{primary},{outline},{shadow},"
        f"{bold},0,0,0,100,100,0,0,1,{style.outline},{style.shadow},2,"
        f"{style.margin_lr},{style.margin_lr},{style.margin_v},1\n"
        f"Style: Hook,{style.font},{style.hook_font_size},{hook_text},{hook_text},{hook_box},"
        f"{hook_box},{bold},0,0,0,100,100,0,0,3,18,0,8,"
        f"{style.margin_lr},{style.margin_lr},{style.hook_margin_v},1\n"
        "\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
    )


def chunk_words(words: list[Word], max_words: int = 3, max_chars: int = 16,
                pause_break: float = 0.5) -> list[list[Word]]:
    """Group words into short on-screen phrases."""
    chunks: list[list[Word]] = []
    cur: list[Word] = []
    for w in words:
        if cur:
            chars = sum(len(x.text) + 1 for x in cur) + len(w.text)
            prev = cur[-1]
            if (
                len(cur) >= max_words
                or chars > max_chars
                or w.start - prev.end >= pause_break
                or prev.text.rstrip().endswith((".", "?", "!", ",", ";", ":"))
            ):
                chunks.append(cur)
                cur = []
        cur.append(w)
    if cur:
        chunks.append(cur)
    return chunks


def karaoke_events(words: list[Word], style: CaptionStyle, clip_duration: float,
                   linger: float = 0.4) -> list[str]:
    """One Dialogue line per word: the phrase is shown with the current word
    highlighted. Events are contiguous within a phrase so nothing flickers."""
    hl = ass_color(style.highlight)
    base = ass_color(style.primary)
    scale = style.highlight_scale
    chunks = chunk_words(words, style.max_words, style.max_chars)
    events: list[str] = []
    for ci, chunk in enumerate(chunks):
        next_start = chunks[ci + 1][0].start if ci + 1 < len(chunks) else clip_duration
        chunk_end = min(chunk[-1].end + linger, next_start, clip_duration)
        texts = [ass_escape(w.text.strip()) for w in chunk]
        if style.uppercase:
            texts = [t.upper() for t in texts]
        for wi, w in enumerate(chunk):
            start = max(0.0, w.start)
            end = chunk[wi + 1].start if wi + 1 < len(chunk) else chunk_end
            end = min(max(end, start + 0.05), clip_duration)
            if end <= start or start >= clip_duration:
                continue
            parts = []
            for k, t in enumerate(texts):
                if k == wi:
                    parts.append(f"{{\\c{hl}\\fscx{scale}\\fscy{scale}}}{t}{{\\c{base}\\fscx100\\fscy100}}")
                else:
                    parts.append(t)
            events.append(
                f"Dialogue: 0,{ass_time(start)},{ass_time(end)},Caption,,0,0,0,,{' '.join(parts)}"
            )
    return events


def build_ass(
    words: list[Word],
    clip_duration: float,
    style: CaptionStyle | None = None,
    hook_text: str | None = None,
    captions: bool = True,
    width: int = 1080,
    height: int = 1920,
) -> str:
    """Build the full ASS document. ``words`` must be relative to clip start."""
    style = style or CaptionStyle()
    lines = [_header(style, width, height)]
    if hook_text:
        end = min(style.hook_duration, clip_duration)
        text = ass_escape(hook_text.strip())
        lines.append(
            f"Dialogue: 1,{ass_time(0)},{ass_time(end)},Hook,,0,0,0,,"
            f"{{\\fad(150,250)}}{text}\n"
        )
    if captions:
        lines.extend(e + "\n" for e in karaoke_events(words, style, clip_duration))
    return "".join(lines)


def shift_words(words: list[Word], offset: float, duration: float) -> list[Word]:
    """Words relative to a clip starting at ``offset`` (clipped to the clip)."""
    out = []
    for w in words:
        s, e = w.start - offset, w.end - offset
        if e <= 0 or s >= duration:
            continue
        out.append(Word(w.text, max(0.0, s), min(duration, e)))
    return out
