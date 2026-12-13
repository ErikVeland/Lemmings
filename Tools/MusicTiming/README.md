# Music timing audit

This tool measures every playable version in the music catalogue. Audio stays local.
The first run downloads the [Beat This!](https://github.com/CPJKU/beat_this) `final0` model.
The game reads the resulting JSON. It does not run Python or the model.

The analysis requires Python 3.11 or later, FFmpeg, and the macOS Swift 6 toolchain.
The recorded run used Python 3.12 on Apple silicon. PyTorch uses MPS when available, or CPU otherwise.

From the project root:

```sh
python3.12 -m venv .build/music-analysis-venv
.build/music-analysis-venv/bin/python -m pip install -r Tools/MusicTiming/requirements.txt
zsh Scripts/analyze-music-timing.sh
zsh Scripts/run-music-timing-tests.sh
zsh Scripts/run-adaptive-dj-playback-tests.sh "$PWD/Sources/Music"
```

Set `MUSIC_TIMING_PYTHON` to use another environment. The script accepts a music directory as its first argument.
That directory must contain `catalogue.json` and every referenced audio file.
The complete scan takes several minutes with MPS. Module WAVs and inference caches stay under `.build/music-timing`.

The script writes:

- `Resources/Music/timing.json`: source hashes, candidate BPM, beat/downbeat timestamps, review reasons, and native tempo maps.
- `Sources/Music/timing.json`: the same data for local playback, when using the default music directory.
- `Documentation/MusicTiming.md`: coverage, method, limitations, and all per-version estimates.

`main.swift` renders one module traversal with the shipped ProTracker renderer.
It follows the renderer's Fxx/Bxx/Dxx clock and identifies the loop start.
It rejects a traversal longer than 600 seconds and reports unsupported timing commands.

`analyze.py` decodes complete recordings to mono 22,050 Hz PCM and detects beats and downbeats.
It keeps the exact four-row tracker clock separate from the estimated musical pulse.
Stable classifications are automated checks, not manual verification.
See the generated report for thresholds and runtime fallbacks.

Inference caches include audio hashes, model hashes, decoder details, and dependency versions.
Module metadata also records the source and renderer hashes. Changed inputs require a fresh render or inference.
To adjust summary thresholds without inference, run:

```sh
.build/music-analysis-venv/bin/python Tools/MusicTiming/analyze.py --summarize-only
cp Resources/Music/timing.json Sources/Music/timing.json
.build/music-analysis-venv/bin/python Tools/MusicTiming/report.py
```

Use `--limit` only with a separate `--output` path for experiments. Partial catalogues must not replace shipping metadata.
Do not change a review flag to stable without correcting and checking the beat and downbeat timestamps.
Replacing only the displayed BPM does not repair a wrong bar phase or a half/double-time interpretation.

## Match passages across versions

`align.py` uses GenErik DJ's `MusicalSpectrumAnalyzer.swift` to measure pitch
classes over time. The adapter uses the same analyser as GenErik DJ. This
maintains a common definition of harmonic features across both projects.
The game reads the generated passage map and does its mixing locally.

The scan compares each documented pair of versions within a composition. It
looks for the same notes and note changes over 6.4 seconds at different tempos.
It can compare transposed versions. Overlapping windows confirm the position of
the same passage. Stable beat grids can refine the position of an accepted
match. The scan stops at the first traversal of a verified source loop.

Use Python with NumPy, FFmpeg and the macOS Swift 6 toolchain. Keep the GenErik
DJ source checkout beside this repository or supply its path with
`--generik-dj`. The generated map records the analyser's SHA-256.

```sh
python3 Tools/MusicTiming/align.py
cp Resources/Music/alignment.json Sources/Music/alignment.json
zsh Scripts/run-music-timing-tests.sh
zsh Scripts/run-adaptive-dj-playback-tests.sh "$PWD/Sources/Music"
```

The bundle contains the map for its catalogue. Its source hashes also work with
the verified playback hashes in previously published soundtrack libraries.
Use `--track` and a separate `--output` path for a partial scan.

## Rhythm-only pause

`rhythm.py` creates two-bar drum loops for recordings with stable measured bars.
Native modules isolate percussion in the player and need no extra audio assets.
The recorded run produced 148 loops; unstable grids and clips with little drum
energy keep the vinyl-stop fallback. These are automated estimates, not manually
verified stems. Separation can leave some melodic bleed.

```sh
.build/music-analysis-venv/bin/python -m pip install -r Tools/MusicTiming/requirements-rhythm.txt
.build/music-analysis-venv/bin/python Tools/MusicTiming/rhythm.py
cp Resources/Music/rhythm.json Sources/Music/rhythm.json
```

The first run downloads the official [Demucs](https://github.com/facebookresearch/demucs)
`htdemucs` model. CPU inference uses four threads, no random shifts and 10% overlap.
Each clip includes one second of context on either side. The tool crops two
measured bars, applies 5 ms edge fades, and writes 16-bit ALAC at the source
recording's sample rate and channel count. Playback never runs the model.

The manifest records source/model/output hashes, selected bars and drum energy.
Cached clips live in `.build/music-rhythm`; derived audio lives in the ignored
`Sources/Music/.rhythm` folder. Bump the cache recipe's `schemaVersion` when
changing the separation or encoding recipe. A changed timing grid, source or
model already invalidates the corresponding cached loop. `--limit` writes a
separate partial manifest and cannot replace shipping metadata.
