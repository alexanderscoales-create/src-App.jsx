import os
import subprocess

import pytest

from clipper.models import Word
from clipper.subtitles import (
    CaptionStyle,
    ass_color,
    ass_escape,
    ass_time,
    build_ass,
    chunk_words,
    escape_filter_path,
    karaoke_events,
    shift_words,
    to_ffmpeg_path,
)
from tests.conftest import needs_ffmpeg


def test_windows_drive_path_escaping():
    # The classic bug: "C:" read as an option separator and "\U" as an escape.
    p = r"C:\Users\Me\My Clips\clip 01.ass"
    assert to_ffmpeg_path(p) == "C:/Users/Me/My Clips/clip 01.ass"
    assert escape_filter_path(p) == r"C\\:/Users/Me/My Clips/clip 01.ass"


def test_unc_and_special_characters_escaping():
    assert to_ffmpeg_path(r"\\server\share\a.ass") == "//server/share/a.ass"
    esc = escape_filter_path(r"D:\it's [best], ok; x.ass")
    # level 1: \' and \:  -> level 2 escapes those backslashes and [ ] , ;
    assert esc == r"D\\:/it\\\'s \[best\]\, ok\; x.ass"
    # POSIX paths without specials are untouched
    assert escape_filter_path("/tmp/out/clip.ass") == "/tmp/out/clip.ass"


def test_ass_time_format():
    assert ass_time(0) == "0:00:00.00"
    assert ass_time(61.234) == "0:01:01.23"
    assert ass_time(3725.999) == "1:02:06.00"
    assert ass_time(-1) == "0:00:00.00"


def test_ass_color_and_escape():
    assert ass_color("#FFE000") == "&H0000E0FF"
    assert ass_color("#112233", alpha=0x80) == "&H80332211"
    with pytest.raises(ValueError):
        ass_color("red")
    assert ass_escape("a {b} c\\N\nd") == "a (b) c/N d"


def test_chunking_breaks_on_punctuation_and_size():
    words = [Word(t, i * 0.3, i * 0.3 + 0.25) for i, t in
             enumerate("Hello there. This is a longer phrase here".split())]
    chunks = chunk_words(words, max_words=3, max_chars=18)
    assert [" ".join(w.text for w in c) for c in chunks][0] == "Hello there."
    assert all(len(c) <= 3 for c in chunks)
    assert sum(len(c) for c in chunks) == len(words)


def test_karaoke_highlights_each_word_once_contiguously():
    words = [Word("one", 0.0, 0.3), Word("two", 0.35, 0.6), Word("three", 0.7, 1.0)]
    style = CaptionStyle(uppercase=True, max_words=3)
    events = karaoke_events(words, style, clip_duration=5.0)
    assert len(events) == 3
    hl = ass_color(style.highlight)
    for ev, word in zip(events, ["ONE", "TWO", "THREE"]):
        assert f"\\c{hl}" in ev and f"}}{word}{{" in ev
    # word 1 ends exactly when word 2 starts (no flicker)
    assert events[0].split(",")[2] == events[1].split(",")[1]


def test_build_ass_with_hook_and_shift():
    words = [Word("Hi", 10.2, 10.5), Word("you.", 10.6, 11.0), Word("late", 30.0, 30.5)]
    rel = shift_words(words, 10.0, 5.0)
    assert [w.text for w in rel] == ["Hi", "you."]
    assert rel[0].start == pytest.approx(0.2)
    doc = build_ass(rel, 5.0, CaptionStyle(), hook_text="Big {hook}")
    assert "PlayResX: 1080" in doc and "PlayResY: 1920" in doc
    assert "Style: Caption," in doc and "Style: Hook," in doc
    assert "Big (hook)" in doc
    assert doc.count("Dialogue:") == 3
    no_caps = build_ass(rel, 5.0, CaptionStyle(), hook_text=None, captions=False)
    assert "Dialogue:" not in no_caps


@needs_ffmpeg
def test_ass_filter_accepts_escaped_nasty_path(tmp_path):
    """Run the real ass filter on a path with spaces, quotes, brackets and commas."""
    name = "dir with spaces, it's [odd];x"
    if os.name != "nt":
        name += " a:b"  # colons are legal in POSIX names - also must survive
    d = tmp_path / name
    d.mkdir()
    ass = d / "subs file.ass"
    ass.write_text(build_ass([Word("Hello", 0.0, 0.5)], 1.0, CaptionStyle()), encoding="utf-8")
    graph = f"color=c=black:s=1080x1920:d=1,ass={escape_filter_path(ass)}"
    proc = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi",
                           "-i", graph, "-frames:v", "1", "-f", "null", "-"],
                          capture_output=True, text=True)
    assert proc.returncode == 0, proc.stderr
