"""Resolve the input: a local file, or a URL downloaded with yt-dlp."""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path


class SourceError(Exception):
    pass


def is_url(value: str) -> bool:
    return bool(re.match(r"^https?://", value.strip(), re.I))


def safe_name(text: str, max_len: int = 60) -> str:
    """File-name-safe slug that is valid on Windows too."""
    text = re.sub(r'[<>:"/\\|?*\x00-\x1f]+', " ", text)
    text = re.sub(r"[^\w\s.-]", "", text, flags=re.UNICODE)
    text = re.sub(r"\s+", "_", text.strip()).strip("._")
    text = text[:max_len].rstrip("._")
    reserved = {"con", "prn", "aux", "nul", *(f"com{i}" for i in range(1, 10)),
                *(f"lpt{i}" for i in range(1, 10))}
    if not text or text.lower() in reserved:
        text = "clip"
    return text


FORMAT = "bv*[height<=1080][ext=mp4]+ba[ext=m4a]/bv*[height<=1080]+ba/b[height<=1080]/b"


def download(url: str, dest_dir: Path, log=print) -> tuple[Path, str]:
    """Download ``url`` with yt-dlp. Returns (file path, title)."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    try:
        import yt_dlp  # type: ignore
    except ImportError:
        yt_dlp = None

    if yt_dlp is not None:
        log(f"Downloading with yt-dlp: {url}")
        opts = {
            "format": FORMAT,
            "merge_output_format": "mp4",
            "outtmpl": str(dest_dir / "%(title).80B [%(id)s].%(ext)s"),
            "restrictfilenames": False,
            "windowsfilenames": True,
            "noplaylist": True,
            "quiet": True,
            "no_warnings": True,
        }
        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                info = ydl.extract_info(url, download=True)
                path = Path(info.get("requested_downloads", [{}])[0].get("filepath")
                            or ydl.prepare_filename(info))
        except Exception as exc:  # yt-dlp raises many types
            raise SourceError(f"yt-dlp failed: {exc}") from exc
        if path.suffix != ".mp4" and path.with_suffix(".mp4").exists():
            path = path.with_suffix(".mp4")
        return path, str(info.get("title") or path.stem)

    exe = shutil.which("yt-dlp")
    if not exe:
        raise SourceError(
            "URL input needs yt-dlp, which is not installed.\n"
            "    pip install yt-dlp\n"
            "or download the video yourself and pass the file path."
        )
    log(f"Downloading with {exe}: {url}")
    template = str(dest_dir / "%(title).80B [%(id)s].%(ext)s")
    proc = subprocess.run(
        [exe, "-f", FORMAT, "--merge-output-format", "mp4", "--no-playlist",
         "--windows-filenames", "-o", template, "--print", "after_move:filepath", url],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    if proc.returncode != 0:
        raise SourceError(f"yt-dlp failed:\n{proc.stderr.strip()[-1500:]}")
    lines = [ln for ln in proc.stdout.strip().splitlines() if ln.strip()]
    if not lines:
        raise SourceError("yt-dlp did not report the downloaded file path")
    path = Path(lines[-1].strip())
    return path, path.stem


def resolve_input(value: str, download_dir: Path, log=print) -> tuple[Path, str, str]:
    """Return (local media path, display title, source reference for the log)."""
    if is_url(value):
        path, title = download(value, download_dir, log=log)
        return path, title, value
    path = Path(value).expanduser()
    if not path.is_file():
        raise SourceError(f"Input file not found: {path}")
    return path.resolve(), path.stem, str(path.resolve())
