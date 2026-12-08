"""Optional: ask Claude to re-rank the best candidates and write hook titles.

Needs the ``anthropic`` package and ``ANTHROPIC_API_KEY``. Every failure mode
(missing package, missing key, network/API error, refusal, malformed reply)
returns the candidates unchanged with a warning, so ``--llm`` never breaks a
run.
"""

from __future__ import annotations

import json
import os
import re

from clipper.models import Candidate

DEFAULT_MODEL = "claude-sonnet-5-5"

SYSTEM_PROMPT = """You are an expert short-form video editor who picks moments from long \
videos that perform well as TikTok / YouTube Shorts / Instagram Reels clips.
For each candidate clip transcript you receive, judge how likely it is to hold \
attention and earn views as a standalone vertical clip: a strong hook in the first \
seconds, a self-contained idea or story with a payoff, emotion, surprise or \
contrarian insight, and no dependency on missing context.
Return a score from 0 to 100 for every candidate, a punchy on-screen hook title \
(max 8 words, no hashtags, no emojis, no clickbait that the clip does not deliver) \
and a short post caption (one sentence, max 120 characters, no hashtags)."""

RESPONSE_SCHEMA = {
    "type": "object",
    "properties": {
        "clips": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "id": {"type": "integer"},
                    "score": {"type": "number"},
                    "title": {"type": "string"},
                    "caption": {"type": "string"},
                },
                "required": ["id", "score", "title", "caption"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["clips"],
    "additionalProperties": False,
}


def build_prompt(candidates: list[Candidate], context: str = "") -> str:
    parts = []
    if context:
        parts.append(f"Source video: {context}\n")
    parts.append("Candidate clips:\n")
    for i, c in enumerate(candidates):
        parts.append(
            f"<candidate id=\"{i}\" duration_seconds=\"{c.duration:.0f}\">\n{c.text}\n</candidate>\n"
        )
    parts.append("\nScore every candidate id listed above.")
    return "\n".join(parts)


def parse_response(text: str, n: int) -> dict[int, dict]:
    """Parse the model's JSON reply into {candidate index: {score,title,caption}}."""
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        m = re.search(r"\{.*\}", text, re.S)
        if not m:
            raise ValueError("no JSON object in reply") from None
        data = json.loads(m.group(0))
    out: dict[int, dict] = {}
    for item in data.get("clips", []):
        try:
            idx = int(item["id"])
            score = max(0.0, min(100.0, float(item["score"])))
        except (KeyError, TypeError, ValueError):
            continue
        if 0 <= idx < n:
            out[idx] = {
                "score": score,
                "title": str(item.get("title", "")).strip().strip('"'),
                "caption": str(item.get("caption", "")).strip(),
            }
    return out


def _call_claude(client, model: str, prompt: str):
    common = dict(
        model=model,
        max_tokens=16000,
        system=SYSTEM_PROMPT,
        messages=[{"role": "user", "content": prompt}],
        output_config={"effort": "medium", "format": {"type": "json_schema", "schema": RESPONSE_SCHEMA}},
    )
    try:
        # Server-side fallback: if the model declines, the API retries on a
        # fallback model inside the same call.
        return client.beta.messages.create(
            betas=["server-side-fallback-2026-07-01"], fallbacks="default", **common
        )
    except TypeError:
        # Older SDK without these parameters.
        return client.messages.create(**common)


def rerank(
    candidates: list[Candidate],
    model: str = DEFAULT_MODEL,
    weight: float = 0.6,
    context: str = "",
    log=print,
) -> list[Candidate]:
    """Blend Claude's score into each candidate's score and set titles.

    final = (1 - weight) * heuristic + weight * llm
    """
    if not candidates:
        return candidates
    if not os.environ.get("ANTHROPIC_API_KEY"):
        log("[llm] ANTHROPIC_API_KEY is not set - skipping LLM re-rank (heuristics only).")
        return candidates
    try:
        import anthropic  # type: ignore
    except ImportError:
        log("[llm] 'anthropic' package not installed (pip install anthropic) - skipping LLM re-rank.")
        return candidates

    try:
        client = anthropic.Anthropic()
        response = _call_claude(client, model, build_prompt(candidates, context))
    except TypeError as exc:
        log(f"[llm] installed anthropic package is too old ({exc}); "
            "run: pip install -U anthropic - skipping LLM re-rank.")
        return candidates
    except anthropic.AuthenticationError:
        log("[llm] API key rejected - skipping LLM re-rank.")
        return candidates
    except anthropic.RateLimitError:
        log("[llm] rate limited - skipping LLM re-rank.")
        return candidates
    except anthropic.APIStatusError as exc:
        log(f"[llm] API error {exc.status_code}: {exc.message} - skipping LLM re-rank.")
        return candidates
    except anthropic.APIConnectionError as exc:
        log(f"[llm] could not reach the API ({exc}) - skipping LLM re-rank.")
        return candidates
    except anthropic.APIError as exc:
        log(f"[llm] API error ({exc}) - skipping LLM re-rank.")
        return candidates

    if getattr(response, "stop_reason", None) == "refusal":
        log("[llm] request was declined - skipping LLM re-rank.")
        return candidates
    text = "".join(getattr(b, "text", "") for b in response.content if getattr(b, "type", "") == "text")
    try:
        results = parse_response(text, len(candidates))
    except (ValueError, json.JSONDecodeError) as exc:
        log(f"[llm] could not parse reply ({exc}) - skipping LLM re-rank.")
        return candidates

    weight = max(0.0, min(1.0, weight))
    for i, c in enumerate(candidates):
        r = results.get(i)
        if not r:
            continue
        c.llm_score = r["score"]
        c.score = (1 - weight) * c.heuristic_score + weight * r["score"]
        if r["title"]:
            c.title = r["title"]
        if r["caption"]:
            c.caption = r["caption"]
        c.reasons.append(f"llm: {r['score']:.0f}/100")
    log(f"[llm] re-ranked {len(results)}/{len(candidates)} candidates with {model}.")
    return sorted(candidates, key=lambda c: (-c.score, c.start))
