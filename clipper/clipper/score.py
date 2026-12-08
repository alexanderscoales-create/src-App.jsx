"""Transparent heuristic scoring of candidate clips.

Every feature is a number in [0, 1]; the final score is a weighted sum scaled
to 0-100. ``Candidate.reasons`` records human-readable notes explaining the
score so you can see *why* a clip was picked (also written to
``candidates.json`` in the run folder).
"""

from __future__ import annotations

import re

from clipper.audio import LoudnessProfile
from clipper.models import Candidate
from clipper.segment import ends_sentence

DEFAULT_WEIGHTS: dict[str, float] = {
    "hook": 0.30,
    "density": 0.15,
    "dead_air": 0.15,
    "loudness": 0.15,
    "clean_start": 0.10,
    "clean_end": 0.05,
    "length": 0.10,
}

HOOK_WINDOW = 3.0

QUESTION_WORDS = {
    "why", "how", "what", "who", "when", "where", "which", "did", "do", "does",
    "is", "are", "can", "could", "should", "would", "will", "have", "has", "ever",
}
NUMBER_WORDS = {
    "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
    "eleven", "twelve", "fifteen", "twenty", "thirty", "fifty", "hundred",
    "thousand", "million", "billion", "first", "second", "third", "half", "double",
    "triple", "percent",
}
STRONG_WORDS = {
    # contrarian / tension
    "never", "nobody", "wrong", "lie", "lies", "lied", "myth", "truth",
    "actually", "secret", "secrets", "mistake", "mistakes", "stop", "worst", "best",
    "only", "everyone", "everybody", "nothing", "always", "impossible", "problem",
    "fail", "failed", "failure", "quit", "hate", "love", "crazy", "insane", "shocking",
    "dangerous", "biggest", "hardest", "easiest", "fastest",
    "honestly", "brutal", "trick", "hack", "warning", "dont", "don't", "can't", "cant",
    "won't", "wont", "rich", "broke", "money", "free", "fired", "dead", "die", "killed",
    "changed", "regret", "embarrassing", "terrified", "obsessed", "unbelievable",
    # attention grabbers / imperatives
    "listen", "look", "imagine", "here's", "heres", "watch", "remember",
    "admit", "confess", "story", "happened", "nobody's",
}
YOU_WORDS = {"you", "your", "you're", "youre", "yourself", "you've", "you'll"}
CONNECTIVES = {
    "and", "but", "so", "because", "or", "which", "that", "then", "also", "like",
    "um", "uh", "plus", "anyway", "cause", "'cause",
}

_TOKEN_RE = re.compile(r"[^\w'%$]+", re.UNICODE)


def tokens(text: str) -> list[str]:
    return [t for t in _TOKEN_RE.split(text.lower().replace("’", "'")) if t]


def _clamp(x: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return max(lo, min(hi, x))


def _ramp(x: float, zero_at: float, one_at: float) -> float:
    """Linear 0->1 between ``zero_at`` and ``one_at`` (either direction)."""
    if one_at == zero_at:
        return 1.0 if x >= one_at else 0.0
    return _clamp((x - zero_at) / (one_at - zero_at))


# --------------------------------------------------------------------------- #
# Individual features
# --------------------------------------------------------------------------- #


def hook_score(c: Candidate, reasons: list[str]) -> float:
    hook_words = [w for w in c.words if w.start < c.start + HOOK_WINDOW]
    if not hook_words:
        reasons.append("no speech in first 3s")
        return 0.0
    toks = tokens(" ".join(w.text for w in hook_words))
    score = 0.0
    first = toks[0] if toks else ""
    first_sentence_is_question = c.first_sentence.rstrip("\"'”) ").endswith("?")
    hook_text = " ".join(w.text for w in hook_words)
    if "?" in hook_text or (first in QUESTION_WORDS and first_sentence_is_question):
        score += 0.35
        reasons.append("hook: opens with a question")
    if any(t.isdigit() or any(ch.isdigit() for ch in t) or t in NUMBER_WORDS or "%" in t or "$" in t
           for t in toks):
        score += 0.2
        reasons.append("hook: contains a number")
    strong = sorted({t for t in toks if t in STRONG_WORDS})
    if strong:
        score += 0.2 if len(strong) == 1 else 0.3
        reasons.append("hook: strong words " + ", ".join(strong[:4]))
    if any(t in YOU_WORDS for t in toks):
        score += 0.15
        reasons.append("hook: talks to 'you'")
    # Getting to the point fast: speech begins immediately.
    if hook_words[0].start - c.start <= 0.4:
        score += 0.05
    return _clamp(score)


def density_score(c: Candidate, reasons: list[str], low: float = 2.0, high: float = 3.8) -> float:
    dur = max(0.1, c.duration)
    wps = len(c.words) / dur
    c.features["words_per_sec"] = wps
    if wps < low:
        s = _ramp(wps, 0.8, low)
        reasons.append(f"slow speech ({wps:.1f} words/s)")
    elif wps > high:
        s = _ramp(wps, 6.0, high)
    else:
        s = 1.0
    return s


def dead_air_score(c: Candidate, reasons: list[str], gap_threshold: float = 0.6) -> float:
    dead = 0.0
    longest = 0.0
    for a, b in zip(c.words, c.words[1:]):
        gap = b.start - a.end
        longest = max(longest, gap)
        if gap > gap_threshold:
            dead += gap - gap_threshold
    # Silence before first word and after last word counts too.
    dead += max(0.0, c.words[0].start - c.start - 0.3)
    dead += max(0.0, c.end - c.words[-1].end - 0.6)
    ratio = dead / max(0.1, c.duration)
    c.features["dead_air_ratio"] = ratio
    c.features["longest_gap"] = longest
    s = 1.0 - _clamp(ratio * 4.0)
    if longest > 2.5:
        s *= 0.6
        reasons.append(f"long pause ({longest:.1f}s)")
    elif ratio > 0.1:
        reasons.append(f"dead air {ratio:.0%}")
    return s


def loudness_score(c: Candidate, profile: LoudnessProfile | None, reasons: list[str]) -> float:
    """Energy of the clip relative to the speaker's typical loudness."""
    if not profile:
        return 0.5  # neutral when we have no audio analysis
    vals = sorted(profile.window(c.start, c.end), reverse=True)
    if not vals:
        return 0.5
    top = vals[: max(1, len(vals) // 5)]
    peak_mean = sum(top) / len(top)
    rel = peak_mean - profile.speech_median()
    c.features["loudness_peak_rel_lu"] = rel
    s = _ramp(rel, -2.0, 6.0)
    if s >= 0.75:
        reasons.append(f"energetic audio (+{rel:.1f} LU peaks)")
    return s


def clean_start_score(c: Candidate, reasons: list[str]) -> float:
    first = c.words[0].text.strip().lstrip("\"'“(‘-")
    if not first:
        return 0.5
    low = first.lower().rstrip(",.")
    if low in CONNECTIVES:
        reasons.append(f"starts with connective '{low}'")
        return 0.35
    if first[0].isalpha() and first[0].islower():
        reasons.append("starts mid-sentence (lowercase)")
        return 0.3
    return 1.0


def clean_end_score(c: Candidate, reasons: list[str]) -> float:
    if ends_sentence(c.words[-1].text):
        return 1.0
    reasons.append("ends without sentence punctuation")
    return 0.4


def length_score(c: Candidate, target: float, min_len: float, max_len: float) -> float:
    span = max(1.0, max(target - min_len, max_len - target))
    return _clamp(1.0 - 0.7 * abs(c.duration - target) / span)


# --------------------------------------------------------------------------- #
# Orchestration
# --------------------------------------------------------------------------- #


def score_candidate(
    c: Candidate,
    profile: LoudnessProfile | None = None,
    weights: dict[str, float] | None = None,
    target_len: float = 35.0,
    min_len: float = 20.0,
    max_len: float = 60.0,
) -> Candidate:
    weights = {**DEFAULT_WEIGHTS, **(weights or {})}
    reasons: list[str] = []
    c.features.clear()
    feats = {
        "hook": hook_score(c, reasons),
        "density": density_score(c, reasons),
        "dead_air": dead_air_score(c, reasons),
        "loudness": loudness_score(c, profile, reasons),
        "clean_start": clean_start_score(c, reasons),
        "clean_end": clean_end_score(c, reasons),
        "length": length_score(c, target_len, min_len, max_len),
    }
    c.features.update(feats)
    total_w = sum(max(0.0, weights.get(k, 0.0)) for k in feats) or 1.0
    c.heuristic_score = 100.0 * sum(feats[k] * max(0.0, weights.get(k, 0.0)) for k in feats) / total_w
    c.score = c.heuristic_score
    c.reasons = reasons
    if not c.title:
        c.title = heuristic_title(c)
    return c


def score_candidates(candidates: list[Candidate], **kwargs) -> list[Candidate]:
    for c in candidates:
        score_candidate(c, **kwargs)
    return sorted(candidates, key=lambda c: (-c.score, c.start))


def select_top(candidates: list[Candidate], n: int, min_gap: float = 1.0) -> list[Candidate]:
    """Greedy pick of the best-scoring candidates that do not overlap."""
    chosen: list[Candidate] = []
    for c in sorted(candidates, key=lambda c: (-c.score, c.start)):
        if len(chosen) >= n:
            break
        if all(not c.overlaps(o, gap=min_gap) for o in chosen):
            chosen.append(c)
    return chosen


def heuristic_title(c: Candidate, max_chars: int = 70) -> str:
    text = c.first_sentence or c.text
    text = re.sub(r"\s+", " ", text).strip()
    if len(text) > max_chars:
        cut = text[:max_chars].rsplit(" ", 1)[0]
        text = cut.rstrip(",;:-. ") + "..."
    elif text.endswith(".") and not text.endswith(".."):
        text = text[:-1]
    return text[:1].upper() + text[1:]
