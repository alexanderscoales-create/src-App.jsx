import subprocess
import sys
import types
from types import SimpleNamespace as NS

import pytest

from clipper import transcribe as tr
from clipper.audio import leading_silence, loudness_profile
from tests.conftest import needs_ffmpeg


def test_missing_faster_whisper_gives_clear_message(monkeypatch):
    monkeypatch.setitem(sys.modules, "faster_whisper", None)  # import -> ImportError
    with pytest.raises(tr.MissingDependencyError) as exc:
        tr.transcribe("x.mp4", log=lambda m: None)
    assert "pip install faster-whisper" in str(exc.value)
    assert "--transcript" in str(exc.value)


def _fake_whisper_module(fail_on_gpu: bool):
    calls = []

    class WhisperModel:
        def __init__(self, model, device, compute_type):
            calls.append((model, device, compute_type))
            self.device = device

        def transcribe(self, path, **kw):
            assert kw["word_timestamps"] is True
            info = NS(language="en", language_probability=0.99, duration=2.0)

            def gen():
                if fail_on_gpu and self.device != "cpu":
                    raise RuntimeError("Library cublas64_12.dll is not found")
                yield NS(end=2.0, words=[NS(word=" Hello", start=0.0, end=0.4),
                                         NS(word=" world.", start=0.5, end=1.0)])
            return gen(), info

    mod = types.ModuleType("faster_whisper")
    mod.WhisperModel = WhisperModel
    return mod, calls


def test_whisper_words_and_cpu_fallback(monkeypatch):
    mod, calls = _fake_whisper_module(fail_on_gpu=True)
    monkeypatch.setitem(sys.modules, "faster_whisper", mod)
    logs = []
    words = tr.transcribe("talk.mp4", model="small", device="auto", log=logs.append)
    assert [(w.text, w.start, w.end) for w in words] == [("Hello", 0.0, 0.4), ("world.", 0.5, 1.0)]
    assert calls == [("small", "auto", "auto"), ("small", "cpu", "int8")]
    assert any("retrying on CPU" in m for m in logs)


@needs_ffmpeg
def test_leading_silence_and_loudness_profile(tmp_path):
    wav = tmp_path / "a b.wav"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i",
                    "anullsrc=r=48000:cl=mono:d=1.5", "-f", "lavfi", "-i",
                    "sine=f=440:r=48000:d=3", "-filter_complex", "[0:a][1:a]concat=n=2:v=0:a=1",
                    str(wav)], check=True)
    assert leading_silence(wav, 0.0) == pytest.approx(1.5, abs=0.1)
    assert leading_silence(wav, 2.0) == 0.0
    prof = loudness_profile(wav)
    assert prof and len(prof.times) > 30
    assert max(prof.window(0.0, 1.0)) < -60      # silence
    assert max(prof.window(2.5, 4.0)) > -30      # tone
