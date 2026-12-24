"""Regenerate UI waveforms and playback levels after editing assets/sounds/text_studio. Requires ffmpeg only at build time."""
from array import array
from math import sqrt
from pathlib import Path
import json
import re
import subprocess

assets = Path(__file__).resolve().parents[1] / "assets"
index = {}
for source in sorted((assets / "sounds/text_studio").glob("*.ogg")):
    signal = array("h", subprocess.check_output([
        "ffmpeg", "-loglevel", "error", "-i", str(source),
        "-ac", "1", "-ar", "12000", "-af", "asetpts=N/SR/TB", "-f", "s16le", "-",
    ]))
    bounds = [len(signal) * i // 128 for i in range(129)]
    parts = [signal[a:b] for a, b in zip(bounds, bounds[1:])]
    rms = [sqrt(sum(x * x for x in block) / len(block)) for block in parts]
    peak = max(rms) or 1
    # Measure the stereo file after Vorbis encoding, including intersample
    # peaks. Pad brief cues for the 400 ms loudness gate (analysis only).
    filters = ["ebur128=peak=true:framelog=verbose"]
    if len(signal) < 12000:
        filters[:0] = ["adelay=200:all=1", "apad=pad_dur=1"]
    report = subprocess.run([
        "ffmpeg", "-hide_banner", "-nostats", "-i", str(source),
        "-af", ",".join(filters), "-f", "null", "-",
    ], check=True, stderr=subprocess.PIPE).stderr.decode("utf-8", errors="replace")
    loudness = float(re.findall(r"I:\s*(-?[0-9.]+) LUFS", report)[-1])
    true_peak = float(re.findall(r"Peak:\s*(-?[0-9.]+) dBFS", report)[-1])
    index[source.name] = {
        "lufs": loudness,
        "truePeakDb": true_peak,
        "ms": round(len(signal) / 12),
        "levels": [round(100 * (power / peak) ** 0.65) for power in rms],
    }
(assets / "data/sound_peaks.json").write_text(
    json.dumps(index, separators=(",", ":")) + "\n", encoding="utf8",
)
print(f"Measured {len(index)} tracks")
