"""Turn a word list into sentences, then into candidate clip windows.

Candidates are always runs of *whole* sentences, so every clip starts at the
beginning of a sentence and ends at the end of one.
"""

from __future__ import annotations

import re

from clipper.models import Candidate, Sentence, Word

_ABBREVIATIONS = {
    "mr.", "mrs.", "ms.", "dr.", "prof.", "sr.", "jr.", "st.", "vs.", "etc.",
    "e.g.", "i.e.", "u.s.", "u.k.", "no.", "approx.", "inc.", "ltd.", "co.",
}
_TERMINAL_RE = re.compile(r"[.!?…]+[\"'”’)\]]*$")


def ends_sentence(word: str) -> bool:
    w = word.strip()
    if not w or w.lower() in _ABBREVIATIONS:
        return False
    return bool(_TERMINAL_RE.search(w))


def _split_long(words: list[Word], max_duration: float) -> list[list[Word]]:
    """Split an over-long sentence at its biggest pause (commas count extra)."""
    if len(words) < 2 or words[-1].end - words[0].start <= max_duration:
        return [words]
    best_i, best_gap = None, -1.0
    for i in range(1, len(words)):
        gap = words[i].start - words[i - 1].end
        if words[i - 1].text.rstrip().endswith((",", ";", ":", "—", "-")):
            gap += 0.3
        # Avoid tiny fragments at either end.
        if i < 3 or len(words) - i < 3:
            gap -= 1.0
        if gap > best_gap:
            best_i, best_gap = i, gap
    assert best_i is not None
    return _split_long(words[:best_i], max_duration) + _split_long(words[best_i:], max_duration)


def split_sentences(
    words: list[Word],
    pause_split: float = 1.0,
    max_sentence: float = 15.0,
) -> list[Sentence]:
    """Group words into sentences using punctuation and long pauses."""
    sentences: list[Sentence] = []
    current: list[Word] = []
    for i, w in enumerate(words):
        current.append(w)
        nxt = words[i + 1] if i + 1 < len(words) else None
        pause = (nxt.start - w.end) if nxt else 0.0
        if nxt is None or ends_sentence(w.text) or pause >= pause_split:
            for part in _split_long(current, max_sentence):
                sentences.append(Sentence(part))
            current = []
    return sentences


def _clip_bounds(
    sentences: list[Sentence], i: int, j: int, pre_pad: float, post_pad: float
) -> tuple[float, float]:
    first, last = sentences[i].words[0], sentences[j].words[-1]
    start = first.start - pre_pad
    if i > 0:
        start = max(start, sentences[i - 1].end)
    end = last.end + post_pad
    if j + 1 < len(sentences):
        end = min(end, sentences[j + 1].start)
    return max(0.0, start), max(end, last.end)


def build_candidates(
    sentences: list[Sentence],
    min_len: float = 20.0,
    max_len: float = 60.0,
    pre_pad: float = 0.15,
    post_pad: float = 0.35,
) -> list[Candidate]:
    """Every run of consecutive sentences whose duration is within [min, max]."""
    if min_len > max_len:
        raise ValueError(f"min_len ({min_len}) must be <= max_len ({max_len})")
    candidates: list[Candidate] = []
    for i in range(len(sentences)):
        for j in range(i, len(sentences)):
            start, end = _clip_bounds(sentences, i, j, pre_pad, post_pad)
            dur = end - start
            if dur > max_len:
                break
            if dur >= min_len:
                words = [w for s in sentences[i:j + 1] for w in s.words]
                candidates.append(Candidate(start, end, words, first_sentence=sentences[i].text))
    if not candidates and sentences:
        # Whole transcript is shorter than min_len: offer it as the only clip.
        start, end = _clip_bounds(sentences, 0, len(sentences) - 1, pre_pad, post_pad)
        if end - start <= max_len:
            words = [w for s in sentences for w in s.words]
            candidates.append(Candidate(start, end, words, first_sentence=sentences[0].text))
    return candidates
