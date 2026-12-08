import pytest

from clipper.models import Word
from clipper.segment import build_candidates, ends_sentence, split_sentences
from tests.conftest import SENTENCES, make_words


def test_ends_sentence():
    assert ends_sentence("done.")
    assert ends_sentence("really?!")
    assert ends_sentence('said."')
    assert not ends_sentence("Mr.")
    assert not ends_sentence("e.g.")
    assert not ends_sentence("3.5")
    assert not ends_sentence("hello,")


def test_split_sentences_on_punctuation():
    words = make_words()
    sents = split_sentences(words)
    assert len(sents) == len(SENTENCES)
    assert sents[2].text == SENTENCES[2]


def test_split_on_long_pause_without_punctuation():
    words = [Word("one", 0, 0.3), Word("two", 0.4, 0.7), Word("three", 2.5, 2.8), Word("four", 2.9, 3.2)]
    sents = split_sentences(words, pause_split=1.0)
    assert [s.text for s in sents] == ["one two", "three four"]


def test_overlong_sentence_is_split():
    words = [Word(f"w{i}", i * 0.5, i * 0.5 + 0.4) for i in range(60)]  # 30s, no punctuation
    sents = split_sentences(words, max_sentence=10.0)
    assert len(sents) >= 3
    assert all(s.end - s.start <= 10.0 for s in sents)
    assert sum(len(s.words) for s in sents) == 60


def test_candidates_respect_length_and_sentence_boundaries():
    words = make_words()
    sents = split_sentences(words)
    cands = build_candidates(sents, min_len=10, max_len=20)
    assert cands
    starts = {s.words[0].start for s in sents}
    ends = {s.words[-1].end for s in sents}
    for c in cands:
        assert 10 <= c.duration <= 20 + 1e-6
        assert c.words[0].start in starts       # snaps to a sentence start
        assert c.words[-1].end in ends          # and a sentence end
        assert c.start <= c.words[0].start and c.end >= c.words[-1].end


def test_candidate_padding_does_not_eat_neighbours():
    words = make_words()
    sents = split_sentences(words)
    for c in build_candidates(sents, min_len=5, max_len=15, pre_pad=5.0, post_pad=5.0):
        before = [w for w in words if w.end <= c.words[0].start]
        after = [w for w in words if w.start >= c.words[-1].end]
        if before:
            assert c.start >= before[-1].end - 1e-9
        if after:
            assert c.end <= after[0].start + 1e-9


def test_short_transcript_falls_back_to_whole():
    words = [Word("Short", 0.0, 0.4), Word("clip.", 0.5, 1.0)]
    cands = build_candidates(split_sentences(words), min_len=20, max_len=60)
    assert len(cands) == 1
    assert cands[0].text == "Short clip."


def test_invalid_lengths():
    with pytest.raises(ValueError):
        build_candidates([], min_len=30, max_len=10)
