import pytest

from clipper.config import DEFAULTS, ConfigError, apply_campaign, deep_merge
from clipper.models import Candidate, Word
from clipper.social import caption_suggestion


def _cfg(campaigns):
    return deep_merge(DEFAULTS, {"campaigns": campaigns}, warn=None)


def test_no_campaign_is_identity():
    cfg = _cfg({})
    assert apply_campaign(cfg, None) == cfg


def test_campaign_overrides_lengths_and_adds_tags():
    cfg = _cfg({"pod": {"min_len": 15, "max_len": 45, "mention": "@host",
                        "hashtags": ["#podcast", "#FYP"], "notes": "1.50 CPM"}})
    out = apply_campaign(cfg, "POD")  # case-insensitive
    assert out["segment"]["min_len"] == 15 and out["segment"]["max_len"] == 45
    assert out["segment"]["target_len"] == 35.0  # still inside 15-45
    assert out["social"]["hashtags"] == ["#fyp", "#shorts", "#podcast"]  # no duplicate #FYP
    assert out["social"]["mention"] == "@host"
    assert out["campaign"] == "pod"
    assert cfg["segment"]["min_len"] == 20.0  # original untouched


def test_target_len_clamped_into_range():
    out = apply_campaign(_cfg({"short": {"min_len": 10, "max_len": 25}}), "short")
    assert out["segment"]["target_len"] == 25


def test_unknown_campaign_lists_available():
    with pytest.raises(ConfigError, match="Available: a, b"):
        apply_campaign(_cfg({"a": {}, "b": {}}), "zzz")


def test_bad_keys_and_ranges_rejected():
    with pytest.raises(ConfigError, match="unknown key"):
        apply_campaign(_cfg({"x": {"hastags": ["#typo"]}}), "x")
    with pytest.raises(ConfigError, match="min_len is greater"):
        apply_campaign(_cfg({"x": {"min_len": 50, "max_len": 30}}), "x")


def test_caption_includes_mention_once():
    words = [Word(t, i * 0.3, i * 0.3 + 0.2) for i, t in enumerate("Savings grow slowly over time.".split())]
    c = Candidate(0.0, words[-1].end, words, first_sentence="Savings grow slowly over time.",
                  title="Savings grow slowly")
    text = caption_suggestion(c, ["#fyp"], 0, mention="host")
    assert text == "Savings grow slowly @host #fyp"
    assert caption_suggestion(c, ["#fyp"], 0) == "Savings grow slowly #fyp"
