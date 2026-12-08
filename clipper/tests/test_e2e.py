"""End-to-end: synthetic video + fake transcript -> rendered vertical clips."""

import csv
import json

import pytest

from clipper.cli import main
from tests.conftest import (
    SENTENCES,
    ffprobe_json,
    make_test_video,
    make_words,
    needs_ffmpeg,
    write_words_json,
)

pytestmark = needs_ffmpeg


def _video_stream(info):
    return next(s for s in info["streams"] if s["codec_type"] == "video")


@pytest.fixture(scope="module")
def media(tmp_path_factory):
    d = tmp_path_factory.mktemp("src") / "My Source, Video's [1]"
    d.mkdir()
    video = make_test_video(d / "long talk.mp4", duration=75.0)
    transcript = d / "talk words.json"
    write_words_json(make_words(SENTENCES * 2, start=0.6), transcript)
    return video, transcript


@pytest.mark.parametrize("layout", ["blur", "crop"])
def test_end_to_end_render(media, tmp_path, layout):
    video, transcript = media
    out = tmp_path / "out dir, it's [x]"
    code = main([str(video), "--transcript", str(transcript), "-o", str(out),
                 "--top", "2", "--min-len", "10", "--max-len", "20",
                 "--layout", layout, "--preset", "ultrafast", "-q",
                 "--config", str(_write_cfg(tmp_path))])
    assert code == 0

    runs = [p for p in out.iterdir() if p.is_dir() and not p.name.startswith("_")]
    assert len(runs) == 1
    run = runs[0]
    mp4s = sorted(run.glob("*.mp4"))
    assert len(mp4s) == 2
    assert not list(run.glob("*.partial.mp4"))

    for mp4 in mp4s:
        info = ffprobe_json(mp4)
        v = _video_stream(info)
        assert (v["width"], v["height"]) == (1080, 1920)
        assert v["codec_name"] == "h264" and v["pix_fmt"] == "yuv420p"
        assert eval(v["avg_frame_rate"]) == pytest.approx(30, abs=0.1)
        a = next(s for s in info["streams"] if s["codec_type"] == "audio")
        assert a["codec_name"] == "aac"
        dur = float(info["format"]["duration"])
        assert 8.0 <= dur <= 21.0

    with open(run / "clips.csv", newline="", encoding="utf-8-sig") as fh:
        rows = list(csv.DictReader(fh))
    assert [r["clip_id"] for r in rows] == ["01", "02"]
    assert {r["file"] for r in rows} == {m.name for m in mp4s}
    for r in rows:
        assert r["source"].endswith("long talk.mp4")
        assert r["hook_title"] and "#" in r["caption_suggestion"]
        assert r["posted_url"] == "" and r["views"] == ""

    # Selected clips do not overlap.
    def secs(t):
        h, m, s = t.split(":")
        return int(h) * 3600 + int(m) * 60 + float(s)
    spans = sorted((secs(r["start"]), secs(r["end"])) for r in rows)
    assert spans[0][1] <= spans[1][0]

    assert (run / "captions.txt").read_text(encoding="utf-8").count("[0") == 2
    assert json.loads((run / "transcript.words.json").read_text(encoding="utf-8"))["words"]
    cands = json.loads((run / "candidates.json").read_text(encoding="utf-8"))
    assert sum(c["selected"] for c in cands) == 2
    assert list((run / "work").glob("*.ass"))


def test_loudness_normalised(media, tmp_path):
    video, transcript = media
    out = tmp_path / "out"
    assert main([str(video), "-t", str(transcript), "-o", str(out), "-n", "1",
                 "--min-len", "10", "--max-len", "20", "--preset", "ultrafast", "-q",
                 "--no-hook-overlay", "--config", str(_write_cfg(tmp_path))]) == 0
    mp4 = next(out.glob("*/*.mp4"))
    import subprocess
    proc = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(mp4), "-af",
                           "ebur128=peak=none", "-f", "null", "-"], capture_output=True, text=True)
    summary = proc.stderr[proc.stderr.rfind("Summary:"):]
    integrated = float(summary.split("I:")[1].split("LUFS")[0])
    assert integrated == pytest.approx(-14.0, abs=1.5)


def test_video_without_audio_and_dry_run(tmp_path):
    video = make_test_video(tmp_path / "silent.mp4", duration=30.0, size="640x360", audio=False)
    transcript = tmp_path / "w.json"
    write_words_json(make_words(SENTENCES[:8], start=0.5), transcript)

    dry = tmp_path / "dry"
    assert main([str(video), "--allow-low-res", "-t", str(transcript), "-o", str(dry), "-n", "1",
                 "--min-len", "8", "--max-len", "15", "--dry-run", "-q"]) == 0
    run = next(dry.iterdir())
    assert not list(run.glob("*.mp4")) and (run / "clips.csv").exists()

    out = tmp_path / "real"
    assert main([str(video), "--allow-low-res", "-t", str(transcript), "-o", str(out), "-n", "1",
                 "--min-len", "8", "--max-len", "15", "--preset", "ultrafast", "-q"]) == 0
    mp4 = next(out.glob("*/*.mp4"))
    info = ffprobe_json(mp4)
    assert (_video_stream(info)["width"], _video_stream(info)["height"]) == (1080, 1920)
    assert any(s["codec_type"] == "audio" for s in info["streams"])  # silent track added


def _write_cfg(tmp_path):
    p = tmp_path / "test.toml"
    p.write_text('[social]\nhashtags = ["#fyp"]\n', encoding="utf-8")
    return p


def test_leading_silence_is_trimmed(tmp_path):
    """Transcript says speech starts at 0.3s but audio is silent until 2s."""
    video = tmp_path / "late start.mp4"
    import subprocess
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                    "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=20",
                    "-f", "lavfi", "-i", "sine=frequency=300:sample_rate=48000:duration=20",
                    "-af", "volume='if(lt(t,2),0,0.5)':eval=frame",
                    "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", "-shortest",
                    str(video)], check=True)
    transcript = tmp_path / "w.json"
    write_words_json(make_words(SENTENCES[:4], start=0.3), transcript)  # spans ~0.3-13.4s
    out = tmp_path / "out"
    # min-len 12 leaves only one candidate: the whole opening, starting at ~0.15s.
    assert main([str(video), "--allow-low-res", "-t", str(transcript), "-o", str(out), "-n", "1",
                 "--min-len", "12", "--max-len", "20", "--dry-run", "-q"]) == 0
    with open(next(out.glob("*/clips.csv")), newline="", encoding="utf-8-sig") as fh:
        row = next(csv.DictReader(fh))
    start = float(row["start"].split(":")[-1])
    assert 1.8 <= start <= 2.0, row["start"]


def test_low_res_source_is_refused_unless_allowed(tmp_path):
    video = make_test_video(tmp_path / "tiny.mp4", duration=40.0, size="284x160")
    transcript = tmp_path / "w.json"
    write_words_json(make_words(SENTENCES, start=0.6), transcript)
    base = [str(video), "--transcript", str(transcript), "-o", str(tmp_path / "out"),
            "--top", "1", "--min-len", "10", "--max-len", "20", "--dry-run", "-q",
            "--no-loudness", "--config", str(_write_cfg(tmp_path))]
    assert main(base) == 2  # refused: the source is far below 720p
    assert main(base + ["--allow-low-res"]) == 0
