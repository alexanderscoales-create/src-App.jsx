"""Run-folder outputs: clips.csv tracking log, captions.txt, candidates.json."""

from __future__ import annotations

import csv
import json
from dataclasses import dataclass
from pathlib import Path

from clipper.models import Candidate

CSV_COLUMNS = [
    "clip_id", "file", "source", "start", "end", "duration", "score",
    "hook_title", "caption_suggestion", "posted_url", "views",
]


def hms(seconds: float) -> str:
    ms = int(round(max(0.0, seconds) * 1000))
    h, rem = divmod(ms, 3_600_000)
    m, rem = divmod(rem, 60_000)
    s, ms = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d}.{ms:03d}"


@dataclass
class ClipRecord:
    clip_id: str
    file: str
    source: str
    start: float
    end: float
    score: float
    hook_title: str
    caption_suggestion: str

    def row(self) -> dict:
        return {
            "clip_id": self.clip_id,
            "file": self.file,
            "source": self.source,
            "start": hms(self.start),
            "end": hms(self.end),
            "duration": f"{self.end - self.start:.2f}",
            "score": f"{self.score:.1f}",
            "hook_title": self.hook_title,
            "caption_suggestion": self.caption_suggestion,
            "posted_url": "",
            "views": "",
        }


def write_csv(records: list[ClipRecord], path: Path) -> None:
    # utf-8-sig so Excel on Windows shows non-ASCII characters correctly.
    with open(path, "w", newline="", encoding="utf-8-sig") as fh:
        writer = csv.DictWriter(fh, fieldnames=CSV_COLUMNS)
        writer.writeheader()
        for r in records:
            writer.writerow(r.row())


def write_captions(records: list[ClipRecord], path: Path) -> None:
    lines = []
    for r in records:
        lines.append(f"[{r.clip_id}] {r.file}  ({hms(r.start)} - {hms(r.end)})")
        lines.append(r.caption_suggestion)
        lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8")


def write_candidates(candidates: list[Candidate], selected: list[Candidate], path: Path,
                     limit: int = 50) -> None:
    chosen = {id(c) for c in selected}
    payload = []
    for c in candidates[:limit]:
        d = c.to_dict()
        d["selected"] = id(c) in chosen
        payload.append(d)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")
