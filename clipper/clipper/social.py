"""Post caption + hashtag suggestions for each clip (no network needed)."""

from __future__ import annotations

import re
from collections import Counter

from clipper.models import Candidate
from clipper.score import NUMBER_WORDS, STRONG_WORDS, tokens

STOPWORDS = set("""
a about above after again against all also am an and any are aren't as at be because been
before being below between both but by can can't cannot could couldn't did didn't do does
doesn't doing don't down during each even ever every few for from further get gets getting
go goes going gonna got had hadn't has hasn't have haven't having he he'd he'll he's her here
here's hers herself him himself his how how's i i'd i'll i'm i've if in into is isn't it it's
its itself just know kind let's like lot make many me might more most much must my myself
need never no nor not now of off on once one only or other ought our ours ourselves out over
own people really right said same say says see she she'd she'll she's should shouldn't so
some something stuff such take than that that's the their theirs them themselves then there
there's these they they'd they'll they're they've thing things think this those though through
to too under until up upon us very want was wasn't way we we'd we'll we're we've well were
weren't what what's when when's where where's which while who who's whom why why's will with
won't would wouldn't yeah yes yet you you'd you'll you're you've your yours yourself
yourselves okay ok um uh actually basically literally gonna wanna gotta
tell tells told telling nobody everybody everyone someone anyone thing things here there
make makes made making take takes took give gives gave keep keeps kept start starts
look looks looked come comes came going doing saying said says talk talks talking
""".split())


def keywords(text: str, k: int = 3) -> list[str]:
    toks = [t.strip("'") for t in tokens(text)]
    skip = STOPWORDS | NUMBER_WORDS | STRONG_WORDS
    toks = [t for t in toks if len(t) >= 4 and t.isalpha() and t not in skip]
    counts = Counter(toks)
    # Repeated words first, then longer (more specific) words; ties keep order.
    order = {w: i for i, w in reversed(list(enumerate(toks)))}
    ranked = sorted(counts, key=lambda w: (-counts[w], -min(len(w), 9), order[w]))
    return ranked[:k]


def hashtags(c: Candidate, base: list[str], k: int = 3) -> list[str]:
    tags: list[str] = []
    for t in list(base) + ["#" + w for w in keywords(c.text, k)]:
        t = t.strip()
        if not t:
            continue
        if not t.startswith("#"):
            t = "#" + t
        t = "#" + re.sub(r"[^\w]", "", t[1:])
        if len(t) > 1 and t.lower() not in (x.lower() for x in tags):
            tags.append(t)
    return tags


def caption_suggestion(c: Candidate, base_tags: list[str], k: int = 3, mention: str = "") -> str:
    line = (c.caption or c.title).strip()
    credit = mention.strip()
    if credit and not credit.startswith("@"):
        credit = "@" + credit
    parts = [line, credit, " ".join(hashtags(c, base_tags, k))]
    return " ".join(p for p in parts if p).strip()
