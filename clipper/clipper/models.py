"""Plain data types shared by every stage of the pipeline."""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(frozen=True)
class Word:
    """One spoken word with absolute timestamps (seconds) in the source."""

    text: str
    start: float
    end: float

    @property
    def duration(self) -> float:
        return max(0.0, self.end - self.start)


@dataclass
class Sentence:
    words: list[Word]

    @property
    def start(self) -> float:
        return self.words[0].start

    @property
    def end(self) -> float:
        return self.words[-1].end

    @property
    def text(self) -> str:
        return join_words(self.words)


@dataclass
class Candidate:
    """A candidate clip: a run of whole sentences, plus its scoring."""

    start: float
    end: float
    words: list[Word]
    first_sentence: str = ""
    features: dict[str, float] = field(default_factory=dict)
    reasons: list[str] = field(default_factory=list)
    score: float = 0.0
    heuristic_score: float = 0.0
    llm_score: float | None = None
    title: str = ""
    caption: str = ""

    @property
    def duration(self) -> float:
        return self.end - self.start

    @property
    def text(self) -> str:
        return join_words(self.words)

    def overlaps(self, other: "Candidate", gap: float = 0.0) -> bool:
        return self.start < other.end + gap and other.start < self.end + gap

    def to_dict(self) -> dict:
        return {
            "start": round(self.start, 3),
            "end": round(self.end, 3),
            "duration": round(self.duration, 3),
            "score": round(self.score, 2),
            "heuristic_score": round(self.heuristic_score, 2),
            "llm_score": None if self.llm_score is None else round(self.llm_score, 2),
            "title": self.title,
            "features": {k: round(v, 3) for k, v in self.features.items()},
            "reasons": self.reasons,
            "text": self.text,
        }


def join_words(words: list[Word]) -> str:
    return " ".join(w.text.strip() for w in words if w.text.strip())
