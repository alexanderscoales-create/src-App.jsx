from clipper.audio import LoudnessProfile, parse_ebur128
from clipper.models import Candidate, Word
from clipper.score import (
    heuristic_title,
    hook_score,
    score_candidate,
    score_candidates,
    select_top,
)
from clipper.segment import build_candidates, split_sentences
from tests.conftest import make_words


def cand(text, start=0.0, wps=3.0, gap_at=None, gap=0.0):
    words, t = [], start
    for i, tok in enumerate(text.split()):
        if gap_at is not None and i == gap_at:
            t += gap
        words.append(Word(tok, t, t + 0.9 / wps))
        t += 1.0 / wps
    first = text.split(".")[0]
    return Candidate(start, t, words, first_sentence=text if "?" in text.split(".")[0] else first)


def test_hook_question_number_you_beats_bland():
    strong = cand("Why do you never have 3 hours free? Here is the truth. More words follow here.")
    bland = cand("The weather was fine and we walked to the shop. More words follow here today.")
    r1, r2 = [], []
    assert hook_score(strong, r1) > hook_score(bland, r2) + 0.4
    assert any("question" in r for r in r1)
    assert any("number" in r for r in r1)
    assert any("you" in r for r in r1)


def test_dead_air_penalised():
    text = " ".join(["Word."] * 60)
    tight = score_candidate(cand(text))
    gappy = score_candidate(cand(text, gap_at=20, gap=6.0))
    assert gappy.features["dead_air"] < tight.features["dead_air"]
    assert any("pause" in r for r in gappy.reasons)


def test_mid_sentence_start_penalised():
    good = score_candidate(cand("Saving money is easy. You just automate it all."))
    lower = score_candidate(cand("saving money is easy. You just automate it all."))
    conj = score_candidate(cand("And saving money is easy. You just automate it all."))
    assert good.features["clean_start"] > lower.features["clean_start"]
    assert good.features["clean_start"] > conj.features["clean_start"]
    assert good.score > conj.score


def test_loudness_feature_uses_profile():
    times = [i / 10 for i in range(600)]
    lufs = [-30.0 if 20 <= t < 40 else -36.0 for t in times]
    prof = LoudnessProfile(times, lufs)
    loud = score_candidate(cand("Hello there. " * 20, start=20.0), profile=prof)
    quiet = score_candidate(cand("Hello there. " * 20, start=0.0), profile=prof)
    assert loud.features["loudness"] > quiet.features["loudness"]
    neutral = score_candidate(cand("Hello there. " * 20), profile=None)
    assert neutral.features["loudness"] == 0.5


def test_parse_ebur128_log():
    log = ("[Parsed_ebur128_0 @ 0x1] t: 0.1   TARGET:-23 LUFS    M:-120.7 S:-120.7  I: -70.0 LUFS\n"
           "[Parsed_ebur128_0 @ 0x1] t: 0.2   TARGET:-23 LUFS    M: -18.5 S:-20.0  I: -19.0 LUFS\n")
    prof = parse_ebur128(log)
    assert prof.times == [0.1, 0.2]
    assert prof.lufs == [-70.0, -18.5]


def test_scores_are_bounded_and_explained():
    sents = split_sentences(make_words())
    scored = score_candidates(build_candidates(sents, 10, 25))
    assert scored == sorted(scored, key=lambda c: -c.score)
    for c in scored:
        assert 0 <= c.score <= 100
        assert set(c.features) >= {"hook", "density", "dead_air", "loudness", "clean_start",
                                   "clean_end", "length"}
        assert c.title


def test_select_top_never_overlaps():
    sents = split_sentences(make_words())
    scored = score_candidates(build_candidates(sents, 8, 20))
    chosen = select_top(scored, 4, min_gap=1.0)
    assert 1 <= len(chosen) <= 4
    for i, a in enumerate(chosen):
        for b in chosen[i + 1:]:
            assert not a.overlaps(b, gap=1.0)
    # The best candidate overall is always picked first.
    assert chosen[0] is scored[0]


def test_weights_change_ranking():
    sents = split_sentences(make_words())
    cands = build_candidates(sents, 8, 20)
    hook_only = score_candidates(cands, weights={k: 0.0 for k in
                                 ["density", "dead_air", "loudness", "clean_start", "clean_end",
                                  "length"]} | {"hook": 1.0})
    assert hook_only[0].features["hook"] == max(c.features["hook"] for c in hook_only)


def test_heuristic_title_truncates():
    c = cand("This is a very long first sentence that goes on and on and on well past any "
             "reasonable title length for a short. Second.")
    t = heuristic_title(c, max_chars=40)
    assert len(t) <= 43 and t.endswith("...")
