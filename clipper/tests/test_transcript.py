import json

import pytest

from clipper.transcribe import (
    TranscriptError,
    distribute_words,
    load_transcript,
    parse_json_transcript,
    parse_subtitles,
    parse_timestamp,
    save_words,
)

SRT = """1
00:00:01,000 --> 00:00:03,000
Hello there, <i>world</i>!

2
00:00:03,500 --> 00:00:06,000
Why does this
work so well?
"""

VTT = """WEBVTT
Kind: captions
Language: en

00:00:00.500 --> 00:00:02.000 align:start position:0%
<c.colorE5E5E5>first line</c>

00:00:02.000 --> 00:00:02.010
first line

00:00:02.010 --> 00:00:04.000
first line
second line here

NOTE this is a comment

01:00.000 --> 01:02.000
minute mark
"""


def test_parse_timestamp_variants():
    assert parse_timestamp("00:00:01,500") == pytest.approx(1.5)
    assert parse_timestamp("01:02:03.250") == pytest.approx(3723.25)
    assert parse_timestamp("02:03.5") == pytest.approx(123.5)
    assert parse_timestamp("1:00:00") == 3600
    with pytest.raises(TranscriptError):
        parse_timestamp("nonsense")


def test_distribute_words_spans_interval():
    words = distribute_words("a longer sentence", 10.0, 13.0)
    assert [w.text for w in words] == ["a", "longer", "sentence"]
    assert words[0].start == pytest.approx(10.0)
    assert words[-1].end == pytest.approx(13.0, abs=0.01)
    assert all(a.end <= b.start + 1e-6 for a, b in zip(words, words[1:]))
    # Longer words get more time.
    assert words[2].duration > words[0].duration


def test_parse_srt_strips_tags_and_keeps_order():
    words = parse_subtitles(SRT)
    assert [w.text for w in words] == ["Hello", "there,", "world!", "Why", "does", "this",
                                       "work", "so", "well?"]
    assert words[0].start == pytest.approx(1.0)
    assert words[3].start == pytest.approx(3.5)
    assert words[-1].end == pytest.approx(6.0, abs=0.01)


def test_parse_vtt_dedupes_rolling_captions():
    words = parse_subtitles(VTT)
    texts = [w.text for w in words]
    assert texts == ["first", "line", "second", "line", "here", "minute", "mark"]
    assert words[2].start >= 2.0
    assert words[-2].start == pytest.approx(60.0)


def test_parse_json_word_list_and_segments():
    words = parse_json_transcript([{"word": " hi", "start": 0, "end": 0.4},
                                   {"text": "there", "start": 0.5, "end": 0.9}])
    assert [w.text for w in words] == ["hi", "there"]

    whisper = {"segments": [
        {"start": 0, "end": 2, "text": "ignored", "words": [
            {"word": "Hello", "start": 0.0, "end": 0.5}, {"word": "you", "start": 0.6, "end": 1.0}]},
        {"start": 2, "end": 4, "text": "no word timings here"},
    ]}
    words = parse_json_transcript(whisper)
    assert [w.text for w in words] == ["Hello", "you", "no", "word", "timings", "here"]
    assert words[2].start == pytest.approx(2.0)

    with pytest.raises(TranscriptError):
        parse_json_transcript({"foo": 1})


def test_load_transcript_files_roundtrip(tmp_path):
    srt = tmp_path / "my transcript.srt"
    srt.write_text(SRT, encoding="utf-8-sig")  # BOM, as Windows editors write it
    words = load_transcript(srt)
    assert len(words) == 9

    out = tmp_path / "words.json"
    save_words(words, out)
    again = load_transcript(out)
    assert [(w.text, w.start, w.end) for w in again] == [(w.text, w.start, w.end) for w in words]
    assert "words" in json.loads(out.read_text(encoding="utf-8"))


def test_load_transcript_errors(tmp_path):
    with pytest.raises(TranscriptError):
        load_transcript(tmp_path / "missing.srt")
    bad = tmp_path / "x.txt"
    bad.write_text("hello")
    with pytest.raises(TranscriptError):
        load_transcript(bad)
    empty = tmp_path / "e.srt"
    empty.write_text("")
    with pytest.raises(TranscriptError):
        load_transcript(empty)
