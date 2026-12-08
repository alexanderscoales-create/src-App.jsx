"""Defaults + clipper.toml loading. CLI flags override the file."""

from __future__ import annotations

import copy
import sys
from pathlib import Path

if sys.version_info >= (3, 11):
    import tomllib
else:  # pragma: no cover - Python 3.10
    try:
        import tomli as tomllib  # type: ignore
    except ImportError:  # pragma: no cover
        tomllib = None  # type: ignore

DEFAULTS: dict = {
    "output": {"dir": "output"},
    "transcribe": {"model": "small", "device": "auto", "compute_type": "default", "language": ""},
    "segment": {
        "min_len": 20.0, "max_len": 60.0, "target_len": 35.0,
        "pause_split": 1.0, "max_sentence": 15.0, "pre_pad": 0.15, "post_pad": 0.35,
    },
    "select": {"top": 5, "min_gap": 1.0},
    "score": {
        "weights": {
            "hook": 0.30, "density": 0.15, "dead_air": 0.15, "loudness": 0.15,
            "clean_start": 0.10, "clean_end": 0.05, "length": 0.10,
        }
    },
    "analysis": {"loudness": True, "min_source_height": 720},
    "llm": {"enabled": False, "model": "claude-sonnet-5-5", "weight": 0.6, "candidates": 12},
    "render": {
        "layout": "blur", "width": 1080, "height": 1920, "fps": 30, "crf": 20,
        "preset": "medium", "audio_bitrate": "192k", "target_lufs": -14.0, "true_peak": -1.5,
        "two_pass_loudnorm": True, "trim_silence": True, "max_trim": 2.0,
        "captions": True, "hook_overlay": True, "blur_strength": 12, "background_dim": 0.08,
    },
    "captions": {
        "font": "Arial", "font_size": 80, "color": "#FFFFFF", "highlight": "#FFE000",
        "outline_color": "#000000", "outline": 6, "shadow": 2, "bold": True,
        "uppercase": True, "max_words": 3, "max_chars": 16, "margin_v": 600,
        "margin_lr": 80, "hook_font_size": 68, "hook_margin_v": 300, "hook_duration": 3.0,
    },
    "social": {"hashtags": ["#fyp", "#shorts"], "keyword_tags": 3, "mention": ""},
    # Named campaign profiles: [campaigns.NAME] in clipper.toml, chosen with --campaign NAME.
    "campaigns": {},
}

# Keys a [campaigns.NAME] table may set, and where each one lands in the config.
CAMPAIGN_KEYS = {
    "min_len": ("segment", "min_len"),
    "max_len": ("segment", "max_len"),
    "target_len": ("segment", "target_len"),
    "top": ("select", "top"),
    "mention": ("social", "mention"),
    "layout": ("render", "layout"),
}


class ConfigError(Exception):
    pass


def deep_merge(base: dict, override: dict, path: str = "", warn=None) -> dict:
    out = copy.deepcopy(base)
    for key, val in override.items():
        where = f"{path}.{key}" if path else key
        free_form = path.startswith("score.weights") or path == "campaigns"
        if key not in out:
            if warn and not free_form:
                warn(f"[config] unknown key '{where}' ignored")
            if free_form:
                out[key] = copy.deepcopy(val)
            continue
        if isinstance(out[key], dict) and isinstance(val, dict):
            out[key] = deep_merge(out[key], val, where, warn)
        else:
            out[key] = val
    return out


def apply_campaign(cfg: dict, name: str | None) -> dict:
    """Apply a [campaigns.NAME] profile: its rules override the general settings,
    and its hashtags are added to (not replacing) the general ones."""
    if not name:
        return cfg
    campaigns = cfg.get("campaigns") or {}
    lookup = {k.lower(): k for k in campaigns}
    key = lookup.get(name.lower())
    if key is None:
        known = ", ".join(sorted(campaigns)) or "none defined in clipper.toml"
        raise ConfigError(f"Unknown campaign '{name}'. Available: {known}")
    prof = campaigns[key]
    if not isinstance(prof, dict):
        raise ConfigError(f"[campaigns.{key}] must be a table")
    out = copy.deepcopy(cfg)
    for field, value in prof.items():
        if field == "hashtags":
            if not isinstance(value, list):
                raise ConfigError(f"[campaigns.{key}] hashtags must be a list")
            merged = list(out["social"]["hashtags"])
            for tag in value:
                if str(tag).lower() not in (t.lower() for t in merged):
                    merged.append(str(tag))
            out["social"]["hashtags"] = merged
        elif field in CAMPAIGN_KEYS:
            section, k = CAMPAIGN_KEYS[field]
            out[section][k] = value
        elif field == "notes":
            continue  # free text for you: payout rate, links, rules
        else:
            raise ConfigError(f"[campaigns.{key}] unknown key '{field}' "
                              f"(allowed: hashtags, notes, {', '.join(CAMPAIGN_KEYS)})")
    seg = out["segment"]
    if seg["min_len"] > seg["max_len"]:
        raise ConfigError(f"[campaigns.{key}] min_len is greater than max_len")
    seg["target_len"] = min(max(seg["target_len"], seg["min_len"]), seg["max_len"])
    out["campaign"] = key
    return out


def find_config(explicit: str | None) -> Path | None:
    if explicit:
        p = Path(explicit).expanduser()
        if not p.is_file():
            raise ConfigError(f"Config file not found: {p}")
        return p
    p = Path.cwd() / "clipper.toml"
    return p if p.is_file() else None


def load_config(explicit: str | None = None, warn=print) -> tuple[dict, Path | None]:
    path = find_config(explicit)
    if path is None:
        return copy.deepcopy(DEFAULTS), None
    if tomllib is None:
        raise ConfigError("Reading clipper.toml on Python 3.10 needs: pip install tomli")
    try:
        with open(path, "rb") as fh:
            data = tomllib.load(fh)
    except tomllib.TOMLDecodeError as exc:
        raise ConfigError(f"Invalid TOML in {path}: {exc}") from exc
    return deep_merge(DEFAULTS, data, warn=warn), path
