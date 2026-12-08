# clipper

Turn a long video (podcast, stream, interview) into ready-to-post vertical
shorts for TikTok, YouTube Shorts and Instagram Reels:

1. **Transcribe** with faster-whisper (word-level timestamps), or reuse an
   existing `.srt` / `.vtt` / `.json` transcript.
2. **Find moments**: split the transcript into sentences, build every 20-60 s
   window of whole sentences, and score each with transparent heuristics
   (hook strength in the first 3 s, speech pace, dead air, loudness peaks,
   clean start/end). Optionally let Claude re-rank the best ones and write
   hook titles (`--llm`).
3. **Render** the top N non-overlapping clips at 1080x1920 (9:16), 30 fps,
   H.264 + AAC, with leading silence trimmed, loudness normalised to -14 LUFS,
   word-by-word karaoke captions and a hook title for the first 3 seconds.
4. **Log** everything to `clips.csv` (with blank `posted_url` / `views` columns
   for tracking and proof), plus a caption + hashtag suggestion per clip.

Works on Windows and Linux with Python 3.10+ and ffmpeg.

---

## Windows: the quick way (no command line)

1. Install Python and ffmpeg once (PowerShell): `winget install --id Python.Python.3.12` and
   `winget install --id Gyan.FFmpeg`, then restart the PC or reopen your windows.
2. Double-click **`windows\setup.bat`** once.
3. Drag a video onto **`windows\Make Clips.bat`**. Type a campaign name if you've set one up in
   `clipper.toml` (or just press Enter). When it finishes, the output folder opens.
4. Post each clip, and paste its link into `clips.csv` under `posted_url`.

## Windows setup

Open **PowerShell** and run:

```powershell
# 1. Python 3.10+ and ffmpeg (skip what you already have)
winget install --id Python.Python.3.12
winget install --id Gyan.FFmpeg
# close and reopen PowerShell so PATH picks them up, then check:
python --version
ffmpeg -version

# 2. Get the code, then from the clipper folder:
cd path\to\clipper
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

If `Activate.ps1` is blocked, run once:
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

**NVIDIA GPU (optional):** faster-whisper uses CUDA automatically when the
CUDA 12 + cuDNN libraries are available, which makes transcription several
times faster. Without them it falls back to the CPU on its own, so this is
optional. `--device cpu` forces the CPU.

## Linux setup

```bash
sudo apt install ffmpeg python3-venv
cd clipper
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
```

All Python dependencies are optional features:

| Package          | Enables                                  |
|------------------|------------------------------------------|
| `faster-whisper` | transcription (not needed with `--transcript`) |
| `yt-dlp`         | URL input                                |
| `anthropic`      | `--llm` re-ranking and hook titles       |
| `tomli`          | reading `clipper.toml` on Python 3.10    |

---

## Usage

Run from the `clipper` folder (where `clipper.toml` lives):

```powershell
# Local file, default settings: top 5 clips, 20-60 s, blurred-background layout
python -m clipper "D:\Videos\Long Podcast Episode.mp4"

# A URL (needs yt-dlp), 8 clips, centre-crop layout
python -m clipper "https://www.youtube.com/watch?v=VIDEO_ID" -n 8 --layout crop

# Reuse a transcript instead of running whisper (much faster re-runs)
python -m clipper talk.mp4 --transcript talk.srt

# Bigger whisper model and fixed language
python -m clipper talk.mp4 --model medium --language en

# Let Claude re-rank the top candidates and write hook titles
$env:ANTHROPIC_API_KEY = "<your key>"      # Linux: export ANTHROPIC_API_KEY=...
python -m clipper talk.mp4 --llm

# Preview the picks without rendering
python -m clipper talk.mp4 --dry-run
```

Each run writes a transcript to its folder (`transcript.words.json`). Pass it
back with `--transcript` to try other settings without transcribing again.

### Options

| Option | Meaning |
|--------|---------|
| `-t, --transcript FILE` | use `.srt`, `.vtt` or `.json` word timings instead of whisper |
| `-m, --model NAME` | whisper model: `tiny`, `base`, `small` (default), `medium`, `large-v3` |
| `--device auto\|cpu\|cuda` | whisper device (default `auto`) |
| `--language CODE` | spoken language, e.g. `en` (default: auto-detect) |
| `-n, --top N` | number of clips (default 5) |
| `--min-len S` / `--max-len S` | clip length range in seconds (default 20 / 60) |
| `--layout blur\|crop` | blurred-background fit (default) or centre crop |
| `--llm` | Claude re-rank + hook titles + post captions |
| `--no-captions` | no burned-in captions |
| `--no-hook-overlay` | no hook title at the start |
| `--crf N` / `--preset P` | x264 quality (default 20) and speed (default `medium`) |
| `--no-loudness` | skip the audio loudness scan |
| `--dry-run` | score and log only, render nothing |
| `-o, --out-dir DIR` | parent output folder (default `output`) |
| `-c, --config FILE` | config file (default `./clipper.toml`) |

Every default lives in [`clipper.toml`](clipper.toml): caption font, colours
and position, scoring weights, hashtags, loudness target and more. Command-line
flags override the file.

### Output

```
output/
  Long_Podcast_Episode_20250101-203000/
    01_Why_nobody_talks_about_this.mp4
    02_The_biggest_mistake_I_made.mp4
    ...
    clips.csv              # tracking log (opens in Excel)
    captions.txt           # post caption + hashtags per clip
    candidates.json        # top 50 scored windows with feature breakdown
    transcript.words.json  # reuse with --transcript
    work/                  # .ass caption files (editable)
```

`clips.csv` columns: `clip_id, file, source, start, end, duration, score,
hook_title, caption_suggestion, posted_url, views`. Fill in `posted_url` and
`views` as you post. That gives you the proof/tracking sheet content-reward
campaigns usually ask for.

---

## How clips are scored

Every candidate is a run of whole sentences between `min_len` and `max_len`.
Each gets seven features in the range 0-1. The score is their weighted sum
scaled to 0-100. Weights are in `[score.weights]`.

| Feature | What it rewards |
|---------|-----------------|
| `hook` | first 3 s contain a question, a number, strong or contrarian words ("never", "secret", "mistake", "stop"...), or address "you" |
| `density` | lively speech (about 2-3.8 words/s) |
| `dead_air` | few long pauses inside the clip |
| `loudness` | louder/energetic peaks relative to the speaker's normal level (ffmpeg `ebur128`) |
| `clean_start` | starts like a real sentence, not "and/so/but..." or lowercase mid-sentence |
| `clean_end` | ends on `.` `?` or `!` |
| `length` | close to `target_len` (35 s) |

The console and `candidates.json` list the reasons behind each score
(e.g. `hook: opens with a question; energetic audio (+4.1 LU peaks)`).
Selected clips never overlap.

With `--llm`, the best 12 non-overlapping candidates go to Claude
(`claude-sonnet-5-5`). It scores them 0-100 and writes a hook title and post
caption for each. The final score is `0.4 * heuristic + 0.6 * llm`. If the key
is missing, the package is missing or the API fails, the run continues with
heuristics only and prints a warning.

---

## Tests

```bash
pip install -r requirements-dev.txt
python -m pytest
```

The end-to-end tests generate a synthetic video with ffmpeg (`testsrc2` + a
sine tone) and a fake transcript. They render real clips into folders whose
names contain spaces, commas, quotes and brackets, then check with ffprobe that
the output is 1080x1920 H.264/AAC at 30 fps and loudness-normalised. They need
ffmpeg on PATH; they do not need whisper or network access.

---

## Limitations

- **No face/speaker tracking.** `crop` takes the centre of the frame. For
  two-person podcasts shot wide, `blur` (the default) is usually safer.
- **Heuristics, not virality prediction.** The scorer finds well-formed,
  punchy segments. It can't tell whether a story is actually interesting.
  `--llm` helps with that. Always watch clips before posting.
- **SRT/VTT word timings are approximate.** Cue times are spread across the
  words in each cue, so karaoke highlighting is less precise than with whisper
  or a word-level JSON transcript.
- **Caption fonts:** the configured font must be installed. libass falls back
  to a default font otherwise. Arial ships with Windows.
- **Platform rules change.** Check each campaign's requirements (required
  tags, mentions, watermark rules) and put the needed hashtags in
  `[social] hashtags`.
