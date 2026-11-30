#!/usr/bin/env python3
"""Export genuine product captures and licensed artwork for the website."""
from pathlib import Path
import hashlib
import io
import os
import json
import shutil
from PIL import Image, ImageCms, ImageDraw, ImageFont, ImageOps
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parent
ASSETS = ROOT / 'assets'
CAPTURES = Path(os.environ.get('LEMMIX_WEBSITE_CAPTURES',
                               '/Volumes/Games/CodexBuilds/UltimateLemmix-WebCapture-110/Selected'))
CURRENT_CAPTURES = Path(os.environ.get('LEMMINGS_WEBSITE_CURRENT_CAPTURES',
                                       '/Volumes/Music/CodexBuilds/WebsiteCaptures-20261130'))
DJ = Path('/Users/veland/GenErik DJ/website/assets')
ASSETS.mkdir(parents=True, exist_ok=True)
records = []

def record(source, outputs, treatment):
    records.append({'source': str(source), 'sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
                    'outputs': outputs, 'treatment': treatment})

def checked_capture(spec):
    directory = CURRENT_CAPTURES if spec.get('current') else CAPTURES
    source = directory / spec['file']
    if hashlib.sha256(source.read_bytes()).hexdigest() != spec['sha256']:
        raise ValueError(f'Capture differs from its source record: {source.name}')
    return source


catalogues = ('screenshots.json', 'lemmings-screenshots.json')
captures = [capture for name in catalogues
            for capture in json.loads((ROOT / 'content' / name).read_text())['captures']]
for capture in captures:
    name = capture['key']
    source = checked_capture(capture)
    with Image.open(source) as raster:
        original = raster.convert('RGB')
        profile = raster.info.get('icc_profile')
        if profile:
            original = ImageCms.profileToProfile(original, io.BytesIO(profile), ImageCms.createProfile('sRGB'))
    if original.size != (capture['width'], capture['height']):
        raise ValueError(f'Capture dimensions differ for {name}.')

    full = ASSETS / f'{name}-full.webp'
    original.save(full, lossless=True, method=5)
    outputs = [full.name]
    for width in capture['widths']:
        size = (width, round(original.height * width / original.width))
        preview = original.resize(size, Image.Resampling.LANCZOS)
        for extension in ('webp', 'jpg'):
            target = ASSETS / f'{name}-{width}.{extension}'
            options = {'method': 5} if extension == 'webp' else {'optimize': True, 'subsampling': 0}
            preview.save(target, quality=94, **options)
            outputs.append(target.name)
    record(source, outputs, 'Full sRGB capture in lossless WebP, plus proportional SDR previews.')
    records[-1]['caption'] = capture['caption']
    if 'hdr' in capture:
        hdr = capture['hdr']
        source = checked_capture(hdr)
        shutil.copyfile(source, ASSETS / hdr['output'])
        record(source, [hdr['output']], hdr['method'])

logo = REPO / 'Resources/UltimateLemmix/MenuArtwork/ultimate-lemmix.png'
shutil.copy2(logo, ASSETS / 'logo.png')
record(logo, ['logo.png'], 'Unmodified current product logo.')
logo_outputs = []
original_logo = Image.open(logo).convert('RGBA')
for width in (480, 960):
    target = ASSETS / f'logo-{width}.webp'
    original_logo.resize((width, round(original_logo.height * width / original_logo.width)),
                         Image.Resampling.LANCZOS).save(target, quality=90, method=6)
    logo_outputs.append(target.name)
record(logo, logo_outputs, 'Proportional responsive conversion of the current logo. No redrawing.')
icon = REPO / 'Resources/UltimateLemmix/AppIcon/UltimateLemmix.png'
app_icon = Image.open(icon).convert('RGB')
icon_sizes = {'favicon.png': 96, 'apple-touch-icon.png': 180, 'app-icon.png': 512}
for name, size in icon_sizes.items():
    app_icon.resize((size, size), Image.Resampling.LANCZOS).save(ASSETS / name, optimize=True)
record(icon, list(icon_sizes), 'Resized from the approved Ultimate Lemmix app icon.')
for name in ['archivo-latin.woff2', 'archivo-OFL.txt']:
    shutil.copy2(DJ / name, ASSETS / name)

lix = Path('/Users/veland/UltimateLemmix/.build/approved-alternative-resources/AlternativeAssets/Lix')
metadata = json.loads((lix / 'sprite-metadata.json').read_text())
sheet_path = lix / 'assets' / metadata['sourcePath']
sheet = Image.open(sheet_path).convert('RGBA')
frames = next(row for row in metadata['rows'] if row['activity'] == 'walker')['frames']
strip = Image.new('RGBA', (34 * len(frames), 34))
for index, frame in enumerate(frames):
    x, y = frame['x'], frame['y']
    sprite = sheet.crop((x, y, x + 34, y + 34))
    pixels = list(sprite.getdata())
    keys = {(0, 0, 0), tuple(metadata['gridRGBA'][:3])}
    sprite.putdata([(r, g, b, 0 if (r, g, b) in keys else a) for r, g, b, a in pixels])
    strip.paste(sprite, (34 * index, 0))
    if index == 0:
        sprite.save(ASSETS / 'walker.png')
strip.save(ASSETS / 'walk-strip.png')
record(sheet_path, ['walker.png', 'walk-strip.png'], 'Extracted published walker frames using pinned metadata and the existing black/grid transparency keys. No redrawing.')
shutil.copy2(lix / 'licences/copying.txt', ASSETS / 'Lix-copying.txt')
shutil.copy2(REPO / 'THIRD_PARTY_NOTICES.md', ASSETS / 'application-notices.txt')
notices = Path('/Volumes/Games/CodexBuilds/UltimateLemmix-Icon110-20261120/MacSigned/Ultimate Lemmix.app/Contents/Resources/Licences')
for notice in ('Lix-font-LICENSE.txt', 'Lix-music-credits.txt'):
    shutil.copy2(notices / notice, ASSETS / notice)

# Use the woodland illustration for link previews and keep the square app icon visible.
woodland = ASSETS / 'moss-bridge.webp'
social = ImageOps.fit(Image.open(woodland).convert('RGB'), (1200, 630), centering=(0.53, 0.5))
draw = ImageDraw.Draw(social)
brand = original_logo.copy()
brand.thumbnail((435, 160), Image.Resampling.LANCZOS)
social.paste(brand, (52, 162), brand)
social.paste(app_icon.resize((100, 100), Image.Resampling.LANCZOS), (57, 48))
font = TTFont(ASSETS / 'archivo-latin.woff2')
font.flavor = None
font_path = ROOT / '.social-font.ttf'
font.save(font_path)
title_font = ImageFont.truetype(str(font_path), 42)
draw.text((56, 324), 'Thousands of ways home.', font=title_font, fill='#fff5da', stroke_width=1, stroke_fill='#162b30')
font_path.unlink()
social.save(ASSETS / 'social.jpg', quality=91, optimize=True)
provenance_path = ROOT / 'image-provenance.json'
provenance = json.loads(provenance_path.read_text()) if provenance_path.exists() else {}
provenance.update({
    'captures': [item for item in records if Path(item['source']).parent != CURRENT_CAPTURES],
    'current_captures': [item for item in records if Path(item['source']).parent == CURRENT_CAPTURES],
    'duoScenes': {'renderer': 'Website/render_duo.py', 'artwork': 'Illustrated graphite foldable in three poses. The interior screens use native build 110 Duo simulator captures at a 100° hinge, with the app’s reserved division and active display verified. The tent poster uses the native Duo cover screenshot at 52° and the film projects the game clock demonstration onto that outer display.', 'outputs': ['duo-book-scene.webp', 'duo-tabletop-scene.webp', 'duo-tent-scene.webp', 'duo-tent-scene.mp4']},
    'ravine': {'output': 'forest-ravine.webp', 'direction': 'A broken bridge above a dark pool. Four walkers approach the cliff while one Lix bobs in the current. Illustrated woodland scenery.'},
    'music': {'output': 'forest-music.webp', 'tool': 'Built-in image generation', 'direction': 'Keep the carved ocarina and its acorn bell on the mossy stump. On the far bank, a Blocker holds out both arms, a Bomber has a white 2 overhead, and a Builder lays a brick step.'},
    'miner': {'output': 'forest-miner.webp', 'tool': 'Built-in image generation', 'direction': 'Replace the satchel with a blond Lix miner striking the mossy ledge with a pickaxe. Keep the miner in focus. Three distant Floaters descend under softly blurred yellow umbrellas.'},
    'detonator': {'output': 'forest-detonator.webp', 'tool': 'Built-in image generation', 'direction': 'One cheerful blond Lix considers an oversized red plunger. Two others follow a sign towards a missing bridge. Cold spruce-blue shadows, a dusky plum sky, and a copper rim light in the mossy forest.'},
    'illustration': 'Project artwork generated for this site from the approved Lix icon and woodland illustration. The creek, burrow, woodland objects, four material textures and two moss-covered button sprites are illustrations. Gameplay images use the captures listed above.',
    'clock': {'outputs': ['duo-desk-clock.mp4', 'duo-desk-clock.webp'], 'source': 'Build 110 GameDeskClockArt.drawFullScreen and DeskClockSimulation, signed Mac app resources. Simulated 14:59 to 15:00 with a fictional Tea break event. 1008 by 692, 27 seconds, 15 frames per second.'},
    'social': 'The woodland illustration with the approved app icon and wordmark.',
    'font': 'Archivo, SIL Open Font License; reused from the existing GenErik DJ website.'
})
provenance_path.write_text(json.dumps(provenance, indent=2) + '\n')
print('Prepared genuine product imagery and local fonts.')
