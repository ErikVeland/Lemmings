#!/usr/bin/env python3
"""Build the product website as complete, independent HTML routes."""
from pathlib import Path
import hashlib
import html
import json
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parent
CONFIG = json.loads((ROOT / 'site.json').read_text())
OUT = ROOT / 'dist'
ORIGIN = CONFIG['origin']
PRODUCTS = {
    'lemmix': {'name': 'Ultimate Lemmix', 'route': '/', 'icon': 'favicon.png',
               'marker': 'walker.png', 'logo': 'logo', 'size': (2172, 724), 'social': 'social.jpg'},
    'lemmings': {'name': 'Ultimate Lemmings', 'route': '/lemmings', 'icon': 'lemmings-icon-128.png',
                 'marker': 'lemmings-icon-128.png', 'logo': 'lemmings-logo', 'size': (960, 253),
                 'social': 'lemmings-social.jpg'},
}


def product_picker(route):
    links = []
    for product in PRODUCTS.values():
        active = ' aria-current="page"' if route == product['route'] else ''
        links.append(f'<a href="{product["route"]}"{active}>'
                     f'<img src="/assets/{product["icon"]}" alt="" width="32" height="32">'
                     f'{product["name"]}</a>')
    return '<nav class="product-picker" aria-label="Choose a game">' + ''.join(links) + '</nav>'


def capture_gallery(items):
    buttons = []
    figures = []
    fallback = []
    for index, item in enumerate(items):
        platform = html.escape(item['platform'])
        image = item['image']
        widths = item['widths']
        width, height = item['size']
        srcset = ', '.join(f'/assets/{image}-{size}.webp {size}w' for size in widths)
        jpg = f'/assets/{image}-{widths[-1]}.jpg'
        identifier = f'capture-{index}'
        pressed = 'true' if index == 0 else 'false'
        hidden = ' hidden' if index else ''
        buttons.append(f'<button type="button" aria-controls="{identifier}" aria-pressed="{pressed}">{platform}</button>')
        figures.append(
            f'<figure class="platform-capture" id="{identifier}"{hidden}><picture>'
            f'<source type="image/webp" srcset="{srcset}" sizes="(max-width: 800px) 94vw, 80vw">'
            f'<img src="{jpg}" alt="{html.escape(item["alt"], quote=True)}" width="{width}" height="{height}" loading="lazy">'
            f'</picture><figcaption>{html.escape(item["caption"])}</figcaption></figure>')
        if index:
            fallback.append(f'<a href="{jpg}">{platform} screenshot</a>')
    return f'''<section class="looking-glass" aria-labelledby="at-home">
  <header><h2 id="at-home">Room for everyone.</h2><p>The same little crowd, with room to stretch.</p></header>
  <div class="capture-picker" data-gallery>
    <div class="capture-tabs" hidden role="group" aria-label="Choose a platform screenshot">{''.join(buttons)}</div>
    {''.join(figures)}
  </div>
  <noscript><p class="paired-links">{''.join(fallback)}</p></noscript>
</section>'''


def build():
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir()
    asset_sources = sorted(path for path in (ROOT / 'assets').rglob('*') if path.is_file())
    asset_stamp = hashlib.sha256(b''.join(path.relative_to(ROOT).as_posix().encode() + path.read_bytes() for path in asset_sources)).hexdigest()[:12]
    asset_prefix = '/assets/' + asset_stamp + '/'
    asset_directory = OUT / 'assets' / asset_stamp
    shutil.copytree(ROOT / 'assets', asset_directory)
    assets = {}
    for name in ['site.css', 'site.js']:
        path = asset_directory / name
        path.write_text(path.read_text().replace('/assets/', asset_prefix))
        hashed = path.stem + '.' + hashlib.sha256(path.read_bytes()).hexdigest()[:12] + path.suffix
        path.rename(path.with_name(hashed))
        assets[name] = asset_prefix + hashed
    manifest = json.loads((ROOT / 'content/manifest.json').read_text())
    if isinstance(manifest, dict):
        manifest = manifest['pages']
    galleries = json.loads((ROOT / 'content/captures.json').read_text())
    pages = [
        {'route':'/', 'file':'home.html', 'product':'lemmix', 'title':'Everybody counts.', 'description':'Learn with the NeoLemmix Introduction Pack and explore Classic fan levels. Own compatible original Lemmings assets? Import your own files for the Ultimate Lemmings experience.'},
        {'route':'/lemmings', 'file':'lemmings.html', 'product':'lemmings', 'title':'Mind the drop.', 'description':'Guide the original little crowd through Classic Lemmings, The Tribes and more in Ultimate Lemmings.'},
    ] + manifest
    pages += [{'route':'/404', 'file':'404.html', 'title':'This way is blocked.', 'description':'That page is not here. Return to Ultimate Lemmix.'}, {'route':'/503', 'file':'503.html', 'title':'A short pause.', 'description':'The site is temporarily unavailable. Try again shortly.'}]
    nav = [('/', 'The game'), ('/upgrade', 'Upgrade'), ('/manual', 'Field guide'), ('/support', 'Get help')]
    footer = nav + [('/privacy','Privacy'),('/privacy/choices','Privacy choices'),('/accessibility','Accessibility'),('/terms','Terms'),('/release-notes','Release notes'),('/legal','Legal'),('/credits','Credits')]
    lemmings_nav = [('/lemmings','The game'), ('/lemmings#first-steps','Campaigns'), ('/lemmings#at-home','Screenshots'), ('/lemmings#desk-clock','Desk Clock')]
    repository = 'https://github.com/ErikVeland/Lemmings'
    def links(items, route):
        return ''.join(f'<a href="{url}"' + (' aria-current="page"' if url == route else '') + f'>{label}</a>' for url, label in items)
    for page in pages:
        route = page['route']; home = 'product' in page; error = route in ('/404','/503')
        product_key = page.get('product', 'lemmix')
        product = PRODUCTS[product_key]
        lemmings = product_key == 'lemmings'
        name = product['name']
        logo = product['logo']
        logo_src = 'logo.png' if not lemmings else 'lemmings-logo-960.webp'
        logo_width, logo_height = product['size']
        social_url = ORIGIN + '/assets/' + product['social']
        social_alt = f'{name} logo and a Mac gameplay capture.'
        theme = '#f4e2c3' if lemmings else '#c6e9ed'
        release_url = repository + '/releases' if lemmings else '/release-notes'
        release_label = 'Mac releases' if lemmings else 'Release notes'
        footer_links = lemmings_nav + [(release_url, 'Releases'), (repository + '/issues', 'Get help')] if lemmings else footer
        footer_status = '' if lemmings else '<p>Available for iPhone, iPad and Apple TV.</p>'
        canonical = ORIGIN + route
        title = page['title'] + ' · ' + name
        body = (ROOT / 'content' / page['file']).read_text()
        body = body.replace('{{contact}}', html.escape(CONFIG['contact'])).replace('{{policy_date}}', CONFIG['policy_date'])
        for field in ("app_store_version", "tvos_app_store_version", "mac_version", "mac_build", "app_store_url"):
            body = body.replace("{{" + field + "}}", html.escape(str(CONFIG[field])))
        for field, count in CONFIG["catalogue"].items():
            body = body.replace("{{" + field + "}}", format(count, ","))
        if home:
            body = body.replace('{{gallery}}', capture_gallery(galleries[product_key]))
        toc = ''
        if not home:
            headings = re.findall(r'<h2\s+id="([^"]+)"[^>]*>(.*?)</h2>', body)
            if headings:
                toc = '<nav class="contents" aria-label="On this page"><p>On this page</p>' + ''.join(f'<a href="#{identifier}">{re.sub("<[^>]+>", "", label)}</a>' for identifier,label in headings) + '</nav>'
            body = f'<header class="document-title"><p class="trail"><a href="/">Ultimate Lemmix</a> / {html.escape(page["title"])}</p><h1>{html.escape(page["title"])}</h1></header><div class="document-layout">{toc}<article class="prose">{body}</article></div>'
        schema = [{'@context':'https://schema.org','@type':'WebSite','name':'Ultimate Lemmix and Ultimate Lemmings','url':ORIGIN+'/', 'inLanguage':'en-AU', 'creator':{'@type':'Person','name':CONFIG['developer']}}]
        if home:
            schema.append({'@context':'https://schema.org','@type':'SoftwareApplication','name':name,'url':canonical,'applicationCategory':'GameApplication','operatingSystem':['macOS','iOS','iPadOS','tvOS'],'description':page['description'],'image':social_url,'author':{'@type':'Person','name':CONFIG['developer']}})
            schema[-1].update(operatingSystem=['macOS'] if lemmings else ['iOS', 'iPadOS', 'tvOS'],
                              softwareVersion=CONFIG['mac_version' if lemmings else 'app_store_version'])
        elif not error:
            schema.append({'@context':'https://schema.org','@type':'BreadcrumbList','itemListElement':[{'@type':'ListItem','position':1,'name':'Ultimate Lemmix','item':ORIGIN+'/'},{'@type':'ListItem','position':2,'name':page['title'],'item':canonical}]})
        document = f'''<!doctype html>
<html lang="en-AU"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(title)}</title><meta name="description" content="{html.escape(page['description'],quote=True)}">
<link rel="canonical" href="{canonical}">{'<meta name="robots" content="noindex,follow">' if error else ''}
<meta property="og:type" content="website"><meta property="og:site_name" content="{name}"><meta property="og:locale" content="en_AU"><meta property="og:title" content="{html.escape(title,quote=True)}"><meta property="og:description" content="{html.escape(page['description'],quote=True)}"><meta property="og:url" content="{canonical}"><meta property="og:image" content="{social_url}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="{social_alt}"><meta name="twitter:card" content="summary_large_image"><meta name="theme-color" content="{theme}">
<link rel="icon" href="/assets/{product['icon']}" type="image/png"><link rel="preload" href="/assets/archivo-latin.woff2" as="font" type="font/woff2" crossorigin><link rel="stylesheet" href="{assets['site.css']}">
<script type="application/ld+json">{json.dumps(schema,ensure_ascii=False).replace('<', chr(92)+'u003c')}</script><script src="{assets['site.js']}" defer></script>
</head><body data-product="{product_key}"><a class="skip" href="#main">Skip to content</a>
<header class="site-header">{product_picker(route)}<nav class="primary-nav" aria-label="Primary">{links(lemmings_nav if lemmings else nav,route)}</nav><a class="release-link" href="{release_url}">{release_label} <span aria-hidden="true">↗</span></a></header>
<main id="main" tabindex="-1" class="{'home' if home else 'document'}">{body}</main>
<footer class="site-footer"><div class="footer-scene" aria-hidden="true"><img src="/assets/{product['marker']}" alt="" width="68" height="68"><span>Home, eventually.</span></div><div class="footer-body"><a href="{product['route']}" class="footer-brand"><picture><source type="image/webp" srcset="/assets/{logo}-480.webp 480w, /assets/{logo}-960.webp 960w" sizes="290px"><img src="/assets/{logo_src}" alt="{name}" width="{logo_width}" height="{logo_height}" loading="lazy"></picture></a><nav aria-label="Footer">{links(footer_links,route)}</nav><div class="footer-note"><p>Made by Erik Veland.<br>A little care goes a long way.</p><p><a href="mailto:{CONFIG['contact']}">{CONFIG['contact']}</a><br>© 2026 Erik Veland</p>{footer_status}</div></div></footer></body></html>'''
        target = OUT / ('index.html' if route == '/' else route.lstrip('/') + '/index.html')
        document = re.sub(r'/assets/(?!' + asset_stamp + '/)', asset_prefix, document)
        target.parent.mkdir(parents=True, exist_ok=True); target.write_text(document)
    public = [p['route'] for p in pages if p['route'] not in ('/404','/503')]
    (OUT/'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join(f'<url><loc>{ORIGIN}{route}</loc></url>' for route in public)+'</urlset>\n')
    (OUT/'robots.txt').write_text(f'User-agent: *\nAllow: /\nSitemap: {ORIGIN}/sitemap.xml\n')
    revision = subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()
    (OUT/'build.json').write_text(json.dumps({'source_revision':revision,'canonical_origin':ORIGIN,'routes':public},indent=2)+'\n')
    print(f'Built {len(pages)} routes in {OUT}')

if __name__ == '__main__':
    build()
