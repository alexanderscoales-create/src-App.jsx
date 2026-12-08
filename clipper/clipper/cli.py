"""Command-line entry point: ``python -m clipper <video or URL> [options]``."""

from __future__ import annotations

import argparse
import sys
import time
from datetime import datetime
from pathlib import Path

from clipper import __version__
from clipper.audio import LoudnessProfile, leading_silence, loudness_profile
from clipper.config import ConfigError, apply_campaign, load_config
from clipper.ffmpeg import FFmpegError, find_tool, probe
from clipper.llm import rerank
from clipper.render import RenderOptions, render_clip
from clipper.report import ClipRecord, hms, write_candidates, write_captions, write_csv
from clipper.score import score_candidates, select_top
from clipper.segment import build_candidates, split_sentences
from clipper.social import caption_suggestion
from clipper.source import SourceError, resolve_input, safe_name
from clipper.subtitles import CaptionStyle
from clipper.transcribe import (
    MissingDependencyError,
    TranscriptError,
    load_transcript,
    save_words,
    transcribe,
)


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="python -m clipper",
        description="Find the best moments in a long video and render vertical 9:16 "
                    "clips with karaoke captions.",
    )
    p.add_argument("input", help="video file path or URL (URLs need yt-dlp)")
    p.add_argument("-o", "--out-dir", help="parent folder for run output (default: output)")
    p.add_argument("-c", "--config", help="path to clipper.toml (default: ./clipper.toml)")
    p.add_argument("--campaign", help="apply a [campaigns.NAME] profile from clipper.toml "
                   "(its length limits, required hashtags and @mention)")
    p.add_argument("-t", "--transcript", help="existing transcript (.srt, .vtt or .json words) "
                                              "instead of running whisper")
    p.add_argument("-m", "--model", help="faster-whisper model (default: small)")
    p.add_argument("--device", help="whisper device: auto, cpu or cuda")
    p.add_argument("--language", help="spoken language code, e.g. en (default: auto)")
    p.add_argument("-n", "--top", type=int, help="number of clips to render (default: 5)")
    p.add_argument("--min-len", type=float, help="minimum clip length in seconds (default: 20)")
    p.add_argument("--max-len", type=float, help="maximum clip length in seconds (default: 60)")
    p.add_argument("--layout", choices=["blur", "crop"], help="blur = fit + blurred background "
                                                              "(default), crop = centre crop")
    p.add_argument("--llm", action="store_true", default=None,
                   help="re-rank with Claude and write hook titles (needs ANTHROPIC_API_KEY)")
    p.add_argument("--captions", action=argparse.BooleanOptionalAction, default=None,
                   help="burn in word-by-word captions (default: on)")
    p.add_argument("--hook-overlay", action=argparse.BooleanOptionalAction, default=None,
                   help="show the hook title for the first 3s (default: on)")
    p.add_argument("--crf", type=int, help="x264 quality, lower is better (default: 20)")
    p.add_argument("--preset", help="x264 preset, e.g. veryfast, medium, slow")
    p.add_argument("--no-loudness", action="store_true",
                   help="skip the audio loudness scan (faster, slightly worse ranking)")
    p.add_argument("--allow-low-res", action="store_true",
                   help="render even if the source is below analysis.min_source_height (default 720p)")
    p.add_argument("--dry-run", action="store_true",
                   help="find and score clips and write the log, but do not render")
    p.add_argument("-q", "--quiet", action="store_true", help="less output")
    p.add_argument("--version", action="version", version=f"clipper {__version__}")
    return p


def apply_overrides(cfg: dict, args: argparse.Namespace) -> dict:
    def put(section: str, key: str, value):
        if value is not None:
            cfg[section][key] = value

    put("output", "dir", args.out_dir)
    put("transcribe", "model", args.model)
    put("transcribe", "device", args.device)
    put("transcribe", "language", args.language)
    put("select", "top", args.top)
    put("segment", "min_len", args.min_len)
    put("segment", "max_len", args.max_len)
    put("render", "layout", args.layout)
    put("render", "captions", args.captions)
    put("render", "hook_overlay", args.hook_overlay)
    put("render", "crf", args.crf)
    put("render", "preset", args.preset)
    if args.llm:
        cfg["llm"]["enabled"] = True
    if args.no_loudness:
        cfg["analysis"]["loudness"] = False
    seg = cfg["segment"]
    if seg["min_len"] > seg["max_len"]:
        raise ConfigError(f"min_len ({seg['min_len']}) is larger than max_len ({seg['max_len']})")
    if not seg["min_len"] <= seg["target_len"] <= seg["max_len"]:
        seg["target_len"] = (seg["min_len"] + seg["max_len"]) / 2
    if cfg["select"]["top"] < 1:
        raise ConfigError("--top must be at least 1")
    return cfg


def render_options(cfg: dict) -> RenderOptions:
    r, c = cfg["render"], cfg["captions"]
    style = CaptionStyle(
        font=c["font"], font_size=int(c["font_size"]), primary=c["color"],
        highlight=c["highlight"], outline_color=c["outline_color"], outline=int(c["outline"]),
        shadow=int(c["shadow"]), bold=bool(c["bold"]), uppercase=bool(c["uppercase"]),
        margin_v=int(c["margin_v"]), margin_lr=int(c["margin_lr"]),
        max_words=int(c["max_words"]), max_chars=int(c["max_chars"]),
        hook_font_size=int(c["hook_font_size"]), hook_margin_v=int(c["hook_margin_v"]),
        hook_duration=float(c["hook_duration"]),
    )
    return RenderOptions(
        layout=r["layout"], width=int(r["width"]), height=int(r["height"]), fps=int(r["fps"]),
        crf=int(r["crf"]), preset=str(r["preset"]), audio_bitrate=str(r["audio_bitrate"]),
        target_lufs=float(r["target_lufs"]), true_peak=float(r["true_peak"]),
        two_pass_loudnorm=bool(r["two_pass_loudnorm"]), captions=bool(r["captions"]),
        hook_overlay=bool(r["hook_overlay"]), blur_strength=int(r["blur_strength"]),
        background_dim=float(r["background_dim"]), style=style,
    )


def run(args: argparse.Namespace) -> int:
    log = (lambda *a, **k: None) if args.quiet else (lambda *a, **k: print(*a, **k, flush=True))
    warn = lambda msg: print(msg, file=sys.stderr, flush=True)  # noqa: E731

    cfg, cfg_path = load_config(args.config, warn=warn)
    cfg = apply_campaign(cfg, args.campaign)
    cfg = apply_overrides(cfg, args)
    if cfg_path:
        log(f"Config: {cfg_path}")
    if cfg.get("campaign"):
        seg = cfg["segment"]
        log(f"Campaign: {cfg['campaign']} ({seg['min_len']:.0f}-{seg['max_len']:.0f}s, "
            f"tags {' '.join(cfg['social']['hashtags'])}"
            f"{', mention ' + cfg['social']['mention'] if cfg['social']['mention'] else ''})")
    find_tool("ffmpeg")
    find_tool("ffprobe")

    out_root = Path(cfg["output"]["dir"]).expanduser()
    media, title, source_ref = resolve_input(args.input, out_root / "_downloads", log=log)
    run_dir = out_root / f"{safe_name(title, 50)}_{datetime.now():%Y%m%d-%H%M%S}"
    run_dir.mkdir(parents=True, exist_ok=True)
    log(f"Source: {media}")
    log(f"Output: {run_dir}")

    info = probe(media)
    if not info.has_video:
        raise FFmpegError(f"{media} has no video stream")
    log(f"Video: {info.width}x{info.height}, {info.duration:.0f}s, "
        f"{'with' if info.has_audio else 'NO'} audio")
    # Low-resolution sources make blurry, rejected clips (sharpness/face checks, reviewers).
    min_h = int(cfg["analysis"].get("min_source_height", 720))
    short_side = min(info.width or 0, info.height or 0)
    if short_side and short_side < min_h:
        msg = (f"Source is only {info.width}x{info.height}. Clips from anything under {min_h}p look "
               "blurry when blown up to 1080x1920 and tend to get rejected. Download the 1080p version "
               "of the source (or pass --allow-low-res to continue anyway).")
        if not args.allow_low_res:
            warn("STOPPED: " + msg)
            return 2
        warn("WARNING: " + msg)

    # 1. Transcript ---------------------------------------------------------
    t0 = time.time()
    if args.transcript:
        words = load_transcript(args.transcript)
        log(f"Transcript: {len(words)} words from {args.transcript}")
    else:
        tc = cfg["transcribe"]
        words = transcribe(media, model=tc["model"], device=tc["device"],
                           compute_type=tc["compute_type"], language=tc["language"] or None,
                           log=log)
        log(f"Transcribed {len(words)} words in {time.time() - t0:.0f}s")
    save_words(words, run_dir / "transcript.words.json")
    if info.duration:
        words = [w for w in words if w.start < info.duration]

    # 2. Candidates ---------------------------------------------------------
    seg = cfg["segment"]
    sentences = split_sentences(words, pause_split=seg["pause_split"], max_sentence=seg["max_sentence"])
    candidates = build_candidates(sentences, seg["min_len"], seg["max_len"],
                                  pre_pad=seg["pre_pad"], post_pad=seg["post_pad"])
    if info.duration:
        for c in candidates:
            c.end = min(c.end, info.duration)
    log(f"Segmented into {len(sentences)} sentences -> {len(candidates)} candidate windows")
    if not candidates:
        warn(f"No candidate clips between {seg['min_len']:.0f}s and {seg['max_len']:.0f}s. "
             "Try a smaller --min-len or larger --max-len.")
        return 1

    # 3. Score ----------------------------------------------------------------
    profile: LoudnessProfile | None = None
    if cfg["analysis"]["loudness"] and info.has_audio:
        log("Scanning audio loudness...")
        try:
            profile = loudness_profile(media)
        except FFmpegError as exc:
            warn(f"Loudness scan failed, continuing without it: {exc}")
    scored = score_candidates(candidates, profile=profile, weights=cfg["score"]["weights"],
                              target_len=seg["target_len"], min_len=seg["min_len"],
                              max_len=seg["max_len"])
    top_n = int(cfg["select"]["top"])
    min_gap = float(cfg["select"]["min_gap"])
    if cfg["llm"]["enabled"]:
        pool = select_top(scored, max(top_n, int(cfg["llm"]["candidates"])), min_gap)
        pool = rerank(pool, model=cfg["llm"]["model"], weight=float(cfg["llm"]["weight"]),
                      context=title, log=log)
        selected = select_top(pool, top_n, min_gap)
    else:
        selected = select_top(scored, top_n, min_gap)
    if len(selected) < top_n:
        log(f"Only {len(selected)} non-overlapping clip(s) available (asked for {top_n}).")

    # 4. Render ---------------------------------------------------------------
    opts = render_options(cfg)
    work_dir = run_dir / "work"
    records: list[ClipRecord] = []
    base_tags = list(cfg["social"]["hashtags"])
    for i, c in enumerate(selected, 1):
        clip_id = f"{i:02d}"
        start = c.start
        if cfg["render"]["trim_silence"] and info.has_audio:
            lead = leading_silence(media, start)
            room = c.end - start - 0.9 * seg["min_len"]
            trim = min(lead - 0.08, float(cfg["render"]["max_trim"]), max(0.0, room))
            if trim > 0.05:
                start += trim
                log(f"  [{clip_id}] trimmed {trim:.2f}s of leading silence")
        c.start = start
        filename = f"{clip_id}_{safe_name(c.title, 40)}.mp4"
        caption = caption_suggestion(c, base_tags, int(cfg["social"]["keyword_tags"]),
                                     mention=str(cfg["social"].get("mention") or ""))
        log(f"[{clip_id}] {hms(c.start)} -> {hms(c.end)} ({c.duration:.1f}s) "
            f"score {c.score:.1f}: {c.title}")
        if c.reasons and not args.quiet:
            log("      " + "; ".join(c.reasons[:5]))
        if not args.dry_run:
            t0 = time.time()
            render_clip(media, info, c.start, c.end, c.words, run_dir / filename, opts,
                        hook_text=c.title, work_dir=work_dir)
            log(f"      rendered {filename} in {time.time() - t0:.0f}s")
        records.append(ClipRecord(clip_id, filename if not args.dry_run else "", source_ref,
                                  c.start, c.end, c.score, c.title, caption))

    write_csv(records, run_dir / "clips.csv")
    write_captions(records, run_dir / "captions.txt")
    write_candidates(scored if not cfg["llm"]["enabled"] else
                     sorted(scored, key=lambda c: (-c.score, c.start)), selected,
                     run_dir / "candidates.json")
    log(f"Done: {len(records)} clip(s). Log: {run_dir / 'clips.csv'}")
    return 0


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:  # don't crash on non-ASCII titles in a legacy Windows console
            stream.reconfigure(errors="replace")  # type: ignore[attr-defined]
        except (AttributeError, ValueError):
            pass
    args = build_parser().parse_args(argv)
    try:
        return run(args)
    except (ConfigError, SourceError, TranscriptError, MissingDependencyError, FFmpegError,
            ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("Interrupted.", file=sys.stderr)
        return 130
