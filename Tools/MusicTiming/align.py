#!/usr/bin/env python3
"""Find shared passages in documented versions of a level song."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import combinations
import hashlib
import json
from pathlib import Path
import subprocess

import numpy as np


ROOT = Path(__file__).resolve().parents[2]
HOP = 0.08
WINDOW = 80
RATES = np.arange(0.65, 1.536, 0.025)
MIN_SCORE = 0.25


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read_json(path):
    return json.loads(path.read_text())


def chroma(variant, timing, profile, args, executable, recipe_hash):
    path = args.music / variant['path']
    source_hash = digest(path)
    if source_hash != timing['sourceSHA256']:
        raise ValueError(f'Stale timing for {path}')
    end = timing['durationSeconds']
    if profile and profile['loop']:
        end = profile['loop']['endFrame'] / profile['sampleRate']
    if path.suffix.lower() == '.mod':
        path = args.cache / 'modules' / (variant['id'] + '.wav')
    audio_hash = digest(path) if path.suffix.lower() == '.wav' else source_hash
    tag = f'{audio_hash}-{recipe_hash[:12]}-{end:.3f}'
    cached = args.cache / 'chroma' / (tag + '.f32')
    if not cached.exists():
        audio = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', path,
                                         '-t', str(end), '-ac', '1', '-ar', '12000', '-f', 'f32le', '-'])
        features = subprocess.check_output([executable], input=audio)
        temporary = cached.with_suffix(f'.{variant["id"]}.tmp')
        temporary.write_bytes(features)
        temporary.replace(cached)
    measured = np.fromfile(cached, dtype='<f4').reshape(-1, 13)
    positions = np.arange(int(end / HOP)) * HOP
    if not measured.size:
        return np.zeros((len(positions), 2, 12), dtype=np.float32)
    frames = np.column_stack([np.interp(positions, measured[:, 0], column)
                              for column in measured[:, 1:].T])
    right = np.searchsorted(measured[:, 0], positions).clip(0, len(measured) - 1)
    distance = np.minimum(abs(positions - measured[right, 0]), abs(positions - measured[np.maximum(0, right - 1), 0]))
    frames -= frames.mean(axis=1, keepdims=True)
    frames /= np.maximum(np.linalg.norm(frames, axis=1, keepdims=True), 1e-6)
    frames[distance > 0.13] = 0
    if not len(frames):
        return np.zeros((0, 2, 12), dtype=np.float32)
    # Compare the notes and how they change. Shared chords alone can occur
    # under a different melody elsewhere in an arrangement.
    padded = np.pad(frames, ((4, 4), (0, 0)), mode='edge')
    total = np.vstack([np.zeros(12), padded.cumsum(axis=0)])
    motion = frames - (total[9:] - total[:-9]) / 9
    motion /= np.maximum(np.linalg.norm(motion, axis=1, keepdims=True), 0.2)
    motion[distance > 0.13] = 0
    return np.stack([frames * np.sqrt(0.8), motion * np.sqrt(0.2)], axis=1).astype(np.float32)


def refine(similarity, start, destination, rate):
    offsets = np.arange(0, WINDOW, 2)
    starts = destination + np.arange(-2, 2.01, 0.25)
    rates = rate + np.arange(-0.024, 0.025, 0.003)
    starts = starts[(starts >= 0) & (starts < similarity.shape[1])]
    rates = rates[(rates >= 0.65) & (rates <= 1.535)]
    if not len(starts) or not len(rates):
        return None
    positions = starts[None, :, None] + rates[:, None, None] * offsets
    lower = positions.astype(int).clip(0, similarity.shape[1] - 2)
    fraction = (positions - lower).clip(0, 1)
    rows = (start + offsets)[None, None, :]
    values = similarity[rows, lower] * (1 - fraction) + similarity[rows, lower + 1] * fraction
    quarters = values.reshape(len(rates), len(starts), 4, -1).mean(axis=3)
    score = values.mean(axis=2)
    valid = (quarters.min(axis=2) >= 0.10) & (starts + rates[:, None] * WINDOW < similarity.shape[1])
    score[~valid] = -1
    row, col = np.unravel_index(score.argmax(), score.shape)
    if score[row, col] < MIN_SCORE:
        return None
    return [start * HOP, starts[col] * HOP, (start + WINDOW) * HOP,
            (starts[col] + rates[row] * WINDOW) * HOP, score[row, col]]


def same_passage(first, second):
    start, end = max(first[0], second[0]), min(first[2], second[2])
    if end - start < 0.9 or abs(first[0] - second[0]) < 2.5:
        return False
    def project(section, position):
        return section[1] + (position - section[0]) * (section[3] - section[1]) / (section[2] - section[0])
    return all(abs(project(first, point) - project(second, point)) < 0.14 for point in (start, end))


def passages(first, second):
    if len(first) <= WINDOW or len(second) <= WINDOW:
        return []
    similarity = first @ second.T
    samples = np.arange(0, WINDOW, 5)
    destinations = np.arange(0, len(second) - int(WINDOW * RATES[0]), 2)
    indices = destinations + (RATES[:, None, None] * samples[None, :, None]).round().astype(int)
    invalid = destinations + RATES[:, None] * WINDOW >= len(second)
    indices = indices.clip(0, len(second) - 1)
    offsets = np.arange(len(samples))[None, :, None]
    sections = []
    last = len(first) - WINDOW
    for start in sorted(set(range(0, last, 34)) | {last}):
        clip = first[start:start + WINDOW]
        if np.linalg.norm(clip.mean(axis=0)) > 0.86 or np.count_nonzero(clip.any(axis=1)) < WINDOW * 0.6:
            continue
        coarse = similarity[start + samples][offsets, indices].mean(axis=1)
        coarse[invalid] = -1
        best_rates = coarse.argmax(axis=0)
        scores = coarse.max(axis=0)
        # Keep distinct repeats if they describe the same passage. The player
        # can then use the one that leaves enough music to finish the fade.
        floor = max(MIN_SCORE - 0.04, float(scores.max()) - 0.16, float(np.percentile(scores, 85)) + 0.08)
        for _ in range(6):
            index = int(scores.argmax())
            if scores[index] < floor:
                break
            found = refine(similarity, start, destinations[index], RATES[best_rates[index]])
            if found:
                sections.append(found)
            scores[max(0, index - 8):index + 9] = -1
    confirmed = []
    for section in sections:
        # Overlapping windows should predict the same position at both ends
        # of their overlap. This rejects a single similar chord progression.
        peers = [p[4] for p in sections if same_passage(section, p)]
        if section[4] >= 0.62 or (peers and (section[4] + max(peers)) / 2 >= 0.37):
            confirmed.append([round(float(value), 4) for value in section])
    return confirmed


def match_versions(first, second):
    if len(first) <= WINDOW or len(second) <= WINDOW:
        return 0, []
    first_key, second_key = first[:, 0].mean(axis=0), second[:, 0].mean(axis=0)
    denominator = max(1e-6, np.linalg.norm(first_key) * np.linalg.norm(second_key))
    shifts = sorted(range(-6, 6), key=lambda shift: -first_key @ np.roll(second_key, shift))
    strongest, best_shift, best = 0, 0, []
    for shift in dict.fromkeys([0] + shifts[:2]):
        if shift and first_key @ np.roll(second_key, shift) / denominator < 0.28:
            continue
        sections = passages(first.reshape(-1, 24), np.roll(second, shift, axis=2).reshape(-1, 24))
        by_position = {}
        for section in sections:
            by_position[section[0]] = max(by_position.get(section[0], 0), section[4])
        if shift and len(by_position) < 3:
            continue
        strength = sum(score - MIN_SCORE for score in by_position.values())
        if strength > strongest * (1.2 if shift else 1):
            strongest, best_shift, best = strength, shift, sections
    return best_shift, best


def refine_with_beats(sections, outgoing, incoming):
    if outgoing['bpmStatus'] != 'estimated-stable' or incoming['bpmStatus'] != 'estimated-stable':
        return sections
    first, second = np.array(outgoing['beats']), np.array(incoming['beats'])
    for section in sections:
        start, destination, end, until, _ = section
        local = first[(first >= start) & (first <= end)]
        projected = destination + (local - start) * (until - destination) / (end - start)
        right = np.searchsorted(second, projected).clip(0, len(second) - 1)
        left = np.maximum(0, right - 1)
        nearest = np.where(abs(second[left] - projected) < abs(second[right] - projected), second[left], second[right])
        good = abs(nearest - projected) <= 0.09
        if np.count_nonzero(good) < 5 or len(np.unique(nearest[good])) < 5:
            continue
        if local[good][-1] - local[good][0] < (end - start) * 0.6:
            continue
        offset = float(np.median(nearest[good] - projected[good]))
        if destination + offset >= 0 and until + offset <= incoming['durationSeconds']:
            section[1] = round(destination + offset, 4)
            section[3] = round(until + offset, 4)
    return sections


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--music', type=Path, default=ROOT / 'Sources/Music')
    parser.add_argument('--generik-dj', type=Path, default=ROOT.parent / 'GenErik DJ')
    parser.add_argument('--cache', type=Path, default=ROOT / '.build/music-alignment')
    parser.add_argument('--output', type=Path, default=ROOT / 'Resources/Music/alignment.json')
    parser.add_argument('--track', action='append', help='Use a separate output path for a partial scan.')
    args = parser.parse_args()
    args.cache = args.cache.resolve()
    if args.track and args.output.resolve() == (ROOT / 'Resources/Music/alignment.json').resolve():
        parser.error('Set --output to a separate path for a partial scan.')
    (args.cache / 'chroma').mkdir(parents=True, exist_ok=True)
    spectrum = args.generik_dj / 'Replica/Sources/TDJCore/MusicalSpectrumAnalyzer.swift'
    spectrum_hash = digest(spectrum)
    adapter = Path(__file__).with_name('AlignmentChroma') / 'main.swift'
    decoder = subprocess.check_output(['ffmpeg', '-version']).splitlines()[0]
    recipe = hashlib.sha256(spectrum.read_bytes() + adapter.read_bytes() + decoder).hexdigest()
    executable = args.cache / 'chroma-extractor'
    subprocess.run(['swiftc', '-O', '-swift-version', '6', spectrum, adapter, '-o', executable], check=True)
    renderer = args.cache / 'render-modules'
    subprocess.run(['swiftc', '-O', '-swift-version', '6', ROOT / 'Sources/NxlvKit/InterfaceLocalisation.swift',
                    ROOT / 'Sources/NxlvKit/ProTrackerModule.swift', Path(__file__).with_name('main.swift'),
                    '-o', renderer], check=True)
    subprocess.run([renderer, args.music, args.cache / 'modules'], check=True, stdout=subprocess.DEVNULL)

    timing = {row['variantID']: row for row in read_json(args.music / 'timing.json')['variants']}
    profiles = {row['variantID']: row for row in read_json(args.music / 'recording-playback.json')['variants']}
    tracks = []
    for track in read_json(args.music / 'catalogue.json')['tracks']:
        if track['role'] not in {'level', 'special', 'seasonal'} or (args.track and track['id'] not in args.track):
            continue
        variants = [v for v in track['variants'] if v['confidence'] == 'documented']
        if len(variants) > 1:
            tracks.append((track['id'], variants))

    def analyse(variant):
        identity = variant['id']
        return identity, chroma(variant, timing[identity], profiles.get(identity), args, executable, recipe)

    pairs = []
    with ThreadPoolExecutor(max_workers=3) as pool:
        for track, variants in tracks:
            features = dict(pool.map(analyse, variants))
            identities = sorted(features, key=lambda identity: (len(features[identity]), identity))
            before = len(pairs)
            for first, second in combinations(identities, 2):
                shift, sections = match_versions(features[first], features[second])
                if sections:
                    sections = refine_with_beats(sections, timing[first], timing[second])
                    pairs.append(dict(first=first, second=second, semitones=shift, sections=sections))
            print(f'{track}: {len(pairs) - before}/{len(identities) * (len(identities) - 1) // 2} pairs', flush=True)
    used = {pair[key] for pair in pairs for key in ('first', 'second')}
    sources = {identity: timing[identity]['sourceSHA256'] for identity in sorted(used)}
    header = dict(schemaVersion=1, spectrumSHA256=spectrum_hash, sources=sources)
    def encode(value):
        return json.dumps(value, separators=(',', ':'))
    staged = args.output.with_suffix('.tmp')
    with staged.open('w') as stream:
        stream.write(encode(header)[:-1] + ',"pairs":[\n')
        stream.write(',\n'.join(map(encode, pairs)))
        stream.write('\n]}\n')
    staged.replace(args.output)
    print(f'{len(pairs)} pairs across {len(used)} versions')


if __name__ == '__main__':
    main()
