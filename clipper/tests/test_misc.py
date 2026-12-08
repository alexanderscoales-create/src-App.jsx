import csv
import json
import subprocess
import sys

from clipper import llm
from clipper.config import DEFAULTS, load_config
from clipper.models import Candidate, Word
from clipper.report import CSV_COLUMNS, ClipRecord, hms, write_csv
from clipper.social import caption_suggestion, hashtags, keywords
from clipper.source import is_url, safe_name
from tests.conftest import ROOT


def _cand(text="Compound interest makes savings grow. Savings compound slowly."):
    words = [Word(t, i * 0.3, i * 0.3 + 0.2) for i, t in enumerate(text.split())]
    return Candidate(0.0, words[-1].end, words, first_sentence=text.split(".")[0] + ".",
                     title="Savings grow slowly")


def test_hms():
    assert hms(0) == "00:00:00.000"
    assert hms(3723.5) == "01:02:03.500"


def test_safe_name_windows_reserved_and_symbols():
    assert safe_name('What? A "clip": part 1/2') == "What_A_clip_part_1_2"
    assert safe_name("CON") == "clip"
    assert safe_name("...") == "clip"
    assert len(safe_name("x" * 200, 40)) == 40


def test_is_url():
    assert is_url("https://www.youtube.com/watch?v=abc")
    assert not is_url(r"C:\videos\talk.mp4")


def test_keywords_and_hashtags():
    c = _cand()
    assert set(keywords(c.text, 2)) == {"compound", "savings"}
    tags = hashtags(c, ["fyp", "#Shorts", "#fyp"], k=2)
    assert tags[:2] == ["#fyp", "#Shorts"]
    assert "#savings" in tags
    assert len(tags) == len({t.lower() for t in tags})
    s = caption_suggestion(c, ["#fyp"])
    assert s.startswith("Savings grow slowly #fyp")


def test_csv_log_columns(tmp_path):
    p = tmp_path / "clips.csv"
    write_csv([ClipRecord("01", "01_x.mp4", "src.mp4", 1.0, 31.5, 77.7, "Title, with comma",
                          "Caption #fyp")], p)
    with open(p, newline="", encoding="utf-8-sig") as fh:
        rows = list(csv.DictReader(fh))
    assert list(rows[0].keys()) == CSV_COLUMNS
    assert rows[0]["hook_title"] == "Title, with comma"
    assert rows[0]["posted_url"] == "" and rows[0]["views"] == ""
    assert rows[0]["duration"] == "30.50"


def test_config_file_merges(tmp_path, monkeypatch):
    cfg_path = tmp_path / "clipper.toml"
    cfg_path.write_text('[select]\ntop = 2\n[render]\nlayout = "crop"\n[score.weights]\nhook = 0.9\n')
    monkeypatch.chdir(tmp_path)
    cfg, path = load_config(None, warn=lambda m: None)
    assert path == cfg_path
    assert cfg["select"]["top"] == 2
    assert cfg["render"]["layout"] == "crop"
    assert cfg["score"]["weights"]["hook"] == 0.9
    assert cfg["render"]["crf"] == DEFAULTS["render"]["crf"]


def test_shipped_config_matches_defaults():
    cfg, _ = load_config(str(ROOT / "clipper.toml"), warn=lambda m: (_ for _ in ()).throw(AssertionError(m)))
    assert cfg == DEFAULTS


def test_llm_degrades_without_key(monkeypatch):
    monkeypatch.delenv("ANTHROPIC_API_KEY", raising=False)
    msgs = []
    cands = [_cand()]
    out = llm.rerank(cands, log=msgs.append)
    assert out == cands and cands[0].llm_score is None
    assert "ANTHROPIC_API_KEY" in msgs[0]


def test_llm_parse_response_and_blend(monkeypatch):
    parsed = llm.parse_response('noise {"clips": [{"id": 0, "score": 150, "title": "T", '
                                '"caption": "C"}, {"id": 9, "score": 1, "title": "x", "caption": ""}]}', 1)
    assert parsed == {0: {"score": 100.0, "title": "T", "caption": "C"}}

    class FakeBlock:
        type = "text"
        text = json.dumps({"clips": [{"id": 0, "score": 10, "title": "Low", "caption": "c0"},
                                     {"id": 1, "score": 90, "title": "High", "caption": "c1"}]})

    class FakeResp:
        stop_reason = "end_turn"
        content = [FakeBlock()]

    import sys
    import types
    fake_sdk = types.ModuleType("anthropic")
    fake_sdk.Anthropic = lambda: object()
    monkeypatch.setitem(sys.modules, "anthropic", fake_sdk)  # works with or without the SDK
    monkeypatch.setenv("ANTHROPIC_API_KEY", "test-key")
    monkeypatch.setattr(llm, "_call_claude", lambda client, model, prompt: FakeResp())
    a, b = _cand(), _cand()
    a.heuristic_score = a.score = 60.0
    b.heuristic_score = b.score = 50.0
    out = llm.rerank([a, b], weight=0.5, log=lambda m: None)
    assert out[0] is b and b.title == "High" and b.caption == "c1"
    assert b.score == 70.0 and a.score == 35.0


def test_cli_help_runs():
    proc = subprocess.run([sys.executable, "-m", "clipper", "--help"], cwd=ROOT,
                          capture_output=True, text=True)
    assert proc.returncode == 0
    assert "--transcript" in proc.stdout and "--layout" in proc.stdout


def test_cli_missing_input_is_clean_error(tmp_path):
    proc = subprocess.run([sys.executable, "-m", "clipper", str(tmp_path / "nope.mp4"),
                           "-o", str(tmp_path)], cwd=ROOT, capture_output=True, text=True)
    assert proc.returncode == 1
    assert "error:" in proc.stderr and "Traceback" not in proc.stderr
