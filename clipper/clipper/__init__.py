"""clipper - turn long videos into vertical short-form clips.

Pipeline: source -> transcript (words) -> sentences -> candidate windows ->
heuristic scoring (+ optional LLM re-rank) -> non-overlapping top N ->
1080x1920 render with burned-in karaoke captions -> tracking log.
"""

__version__ = "0.1.0"
