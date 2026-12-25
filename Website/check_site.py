#!/usr/bin/env python3
"""Check generated routes, references, metadata and image dimensions."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit, unquote
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'dist'
CONFIG = json.loads((ROOT / 'site.json').read_text())
ORIGIN = CONFIG['origin']

class Page(HTMLParser):
    def __init__(self, path):
        super().__init__(convert_charrefs=True)
        self.path = path
        self.ids = set()
        self.links = []
        self.title = 0
        self.h1 = 0
        self.canonical = []
        self.errors = []
        self.feed(path.read_text())

    def handle_starttag(self, tag, attributes):
        a = dict(attributes)
        if a.get('id'):
            if a['id'] in self.ids:
                self.errors.append('Duplicate ID: ' + a['id'])
            self.ids.add(a['id'])
        if tag == 'h1': self.h1 += 1
        if tag == 'title': self.title += 1
        if tag == 'html' and a.get('lang') != 'en-AU': self.errors.append('Incorrect language')
        if tag == 'img' and not all(key in a for key in ('alt','width','height')):
            self.errors.append('Image needs alt and intrinsic dimensions')
        if tag == 'link' and a.get('rel') == 'canonical': self.canonical.append(a.get('href'))
        for key in ('href','src','poster'):
            if key in a:
                if not a[key] or a[key] == '#': self.errors.append('Empty link')
                self.links.append(a[key])
        if 'srcset' in a:
            self.links += [item.strip().split()[0] for item in a['srcset'].split(',')]

pages = {path: Page(path) for path in OUT.rglob('*.html')}
errors = []
titles = set()
for path, page in pages.items():
    route = '/' + path.parent.relative_to(OUT).as_posix()
    if route == '/.': route = '/'
    if page.canonical != [ORIGIN + route]: page.errors.append('Incorrect canonical URL')
    if page.h1 != 1 or page.title != 1: page.errors.append('Requires exactly one title and h1')
    text = path.read_text()
    if route in ('/', '/manual', '/release-notes', '/support', '/upgrade'):
        if re.search(r'three (?:independent |open |original |starter )*(?:puzzles|levels)|no public release yet',
                     re.sub(r'<[^>]+>', ' ', text), re.I):
            page.errors.append('Obsolete starter or availability claim')
    if route in ('/', '/lemmings', '/release-notes') and format(CONFIG['lemmings_level_count'], ',') not in text:
        page.errors.append('Missing full Ultimate Lemmings catalogue total')
    if route in ('/', '/release-notes'):
        c = CONFIG['catalogue']
        if format(c['fan_entries'] + c['mac_neo_files'], ',') not in text:
            page.errors.append('Missing bundled Ultimate Lemmix catalogue total')
    if route == '/ar':
        showcase = text.partition('<main ')[2].partition('</main>')[0]
        store_links = re.findall(r'href="(https://apps[.]apple[.]com/[^"]+)"', showcase)
        if store_links != [CONFIG['ar_app_store_url']] or 'visionOS' not in text:
            page.errors.append('Expected one Vision Pro App Store destination')
        if not all(marker in showcase for marker in (
            'Lemmings on the table.', 'One of the Workshop puzzles',
            'rendered offline in RealityKit', 'stock visionOS Simulator room',
            'href="/lemmings"', 'href="/"',
        )):
            page.errors.append('Expected separate cinematic and simulator labels and both product links')
        if len(re.findall(r'<img[^>]+src="[^"]*vision-[^"]*\.webp"',text)) != 3:
            page.errors.append('Expected three visionOS gameplay captures')
        clips = re.findall(r'<video\b[^>]*>', showcase)
        if len(clips) != 5 or any(
            'controls' not in clip or 'autoplay' in clip or 'poster=' not in clip
            or 'preload="none"' not in clip for clip in clips
        ):
            page.errors.append('Expected five playable, non-autoplay tabletop clips with posters')
        for stem in ('tabletop-showcase-lemmings', 'tabletop-showcase',
                     'vision-tribes-table', 'vision-chronicles-table', 'vision-neolemmix-tabletop'):
            if f'/{stem}.mp4"' not in showcase:
                page.errors.append('Missing visionOS gameplay video: ' + stem)
    if route in ('/', '/lemmings', '/graphics') and 'href="/ar"' not in text:
        page.errors.append('Missing visionOS showcase link')
    if route == '/leaderboard':
        for marker in ('data-country-board', 'data-rescue-total', 'data-rescue-unattributed', 'data-rescue-small',
                       'data-rescue-rows', 'role="status"', 'href="/privacy#country-rescues"'):
            if marker not in text: page.errors.append('Missing country leaderboard marker: ' + marker)
    if route in ('/', '/lemmings') and 'href="/leaderboard"' not in text:
        page.errors.append('Missing rescue leaderboard link')
    if route in ('/', '/lemmings'):
        coverage = re.search(r'<section class="press-strip" aria-labelledby="press-heading">.*?</section>', text, re.S)
        expected = {
            'https://www.emunews.fr/en/emulators/lemmings-ultimate-lemmings.html',
            'https://thearchive.hiro.report/category/apps/' if route == '/' else
            'https://www.macsourceports.com/game/lemmings/',
        }
        if not coverage or 'As featured on…' not in coverage.group() or set(re.findall(r'href="([^"]+)"', coverage.group())) != expected:
            page.errors.append('Incorrect edition-specific independent coverage links')
        panels = re.search(r'<section id="play-beyond".*?</section>', text, re.S)
        if not panels or not all(marker in panels.group() for marker in (
            'href="/#duo"', 'href="/ar"', 'duo-tabletop-scene.webp', 'vision-tabletop.webp',
            'Ultimate Lemmix on Duo', 'Ultimate Lemmix AR on Apple Vision Pro',
        )):
            page.errors.append('Missing the Duo or Apple Vision Pro showcase on a product page')
    if route == '/graphics':
        videos = re.findall(r'<video\b[^>]*>', text)
        sources = [video for video in videos if 'class="game-compare-source"' in video]
        clips = [video for video in videos if video not in sources]
        if len(sources) != 1 or not all(key in sources[0] for key in ('muted', 'playsinline', ' loop ', 'preload="none"')) or 'autoplay' in sources[0]:
            page.errors.append('The comparison must use one silent looping frame source without autoplay or preload')
        fallback = [video for video in clips if 'data-compare-fallback' in video]
        if len(fallback) != 1 or ' loop ' not in fallback[0]:
            page.errors.append('The comparison fallback must loop after Play as well')
        if len(clips) != 7 or any('controls' not in clip or 'autoplay' in clip or 'poster=' not in clip or 'preload="none"' not in clip for clip in clips):
            page.errors.append('Showcase clips must have posters and controls without autoplay or preload')
    if route in ('/', '/lemmings', '/release-notes') and 'href="/graphics"' not in text:
        page.errors.append('Missing graphics showcase link')
    if route == '/release-notes':
        for section, key in (('mobile', 'app_store_version'), ('tv', 'tvos_app_store_version'), ('mac', 'mac_version')):
            match = re.search(rf'<section aria-labelledby="{section}"[^>]*>(.*?)</section>', text, re.S)
            body = match.group(1) if match else ''
            if section == 'mac' and (f"/releases/tag/v{CONFIG[key]}" not in body or f"build {CONFIG['mac_build']}" not in body):
                page.errors.append('Incorrect Mac release link or build')
            if f"Version {CONFIG[key]}" not in body:
                page.errors.append('Missing platform version ' + key)
        for key, count in CONFIG['catalogue'].items():
            if not re.search(r'(?<![\d,])' + format(count, ',') + r'(?![\d,])', text):
                page.errors.append('Missing catalogue count ' + key)
        if 'Just Digging Into NeoLemmix' not in text or 'IchoTolot' not in text:
            page.errors.append('Missing offline lesson or author')
    title = re.search(r'<title>(.*?)</title>', text).group(1)
    if title in titles: page.errors.append('Duplicate title')
    titles.add(title)
    if re.search(r'\b(?:TODO|lorem ipsum|placeholder)\b|\{\{', text, re.I): page.errors.append('Unfinished content')
    for link in page.links:
        url = urlsplit(link)
        if url.scheme or url.netloc: continue
        if url.path == '/download/mac': continue  # Served by the download resolver.
        if url.path == '/api/rescue-countries' and not url.query: continue  # Same-origin public aggregate GET.
        if not url.path:
            target = path
        else:
            target = (OUT / unquote(url.path).lstrip('/')) if url.path.startswith('/') else path.parent / unquote(url.path)
            if target.is_dir(): target /= 'index.html'
        if not target.is_file(): page.errors.append('Missing internal target: ' + link)
        elif url.fragment and target in pages and unquote(url.fragment) not in pages[target].ids:
            page.errors.append('Missing anchor: ' + link)
    for issue in page.errors: errors.append(f'{route}: {issue}')
for css in (OUT / 'assets').rglob('*.css'):
    for url in re.findall(r'url\([\'"]?([^\)\'\"]+)', css.read_text()):
        if url.startswith('/') and not (OUT/url.lstrip('/')).is_file(): errors.append('Missing CSS asset: '+url)
showcase_media = json.loads((ROOT / 'image-provenance.json').read_text())['graphicsShowcase']['sha256']
built_showcase_media = {path.name: hashlib.sha256(path.read_bytes()).hexdigest()
                        for path in (OUT / 'assets').glob('*/graphics-*')}
if built_showcase_media != showcase_media:
    errors.append('Graphics showcase media differs from its recorded provenance')
assert len(pages) == 17, 'Expected both product pages, thirteen feature and guide pages, and two error pages'
assert not errors, '\n'.join(errors)
print(f'PASS {len(pages)} complete routes, internal links and anchors, metadata, images and CSS references')
