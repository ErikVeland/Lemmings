"""Resolve the current Mac fresh-install download without changing Sparkle's full update."""

import base64
from http.server import BaseHTTPRequestHandler
import json
import re
import socket
from urllib.request import Request, urlopen
from xml.etree import ElementTree

FEED = 'https://raw.githubusercontent.com/ErikVeland/Lemmings/main/appcast.xml'
API = 'https://api.github.com/repos/ErikVeland/Lemmings/releases/tags/'
NS = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
ARCHIVE = re.compile(
    r'https://github\.com/ErikVeland/Lemmings/releases/download/'
    r'v(?P<version>[0-9]+(?:\.[0-9]+)+)/UltimateLemmings-(?P=version)-build(?P<build>[0-9]+)\.zip'
)
MAX_METADATA = 1024 * 1024


def latest_archive(feed):
    candidates = []
    for item in ElementTree.fromstring(feed).findall('./channel/item'):
        enclosure = item.find('enclosure')
        if enclosure is None:
            continue
        url = enclosure.get('url', '')
        match = ARCHIVE.fullmatch(url)
        length = enclosure.get('length', '')
        try:
            signature = base64.b64decode(enclosure.get(NS + 'edSignature', ''), validate=True)
        except (ValueError, TypeError):
            continue
        if (match and item.findtext(NS + 'version') == match['build']
                and item.findtext(NS + 'shortVersionString') == match['version']
                and length.isdecimal() and int(length) > 0 and len(signature) == 64):
            candidates.append((int(match['build']), match['version'], url, int(length)))
    return max(candidates)


def matching_slim(latest, release):
    """Return only a positively identified uploaded companion, never a guessed dead link."""
    build, version, full, length = latest
    if (not isinstance(release, dict) or release.get('tag_name') != 'v' + version
            or release.get('draft') is not False or release.get('prerelease') is not False):
        return None
    assets = release.get('assets')
    if not isinstance(assets, list):
        return None
    prefix = f'UltimateLemmings-{version}-build{build}'
    def matching(name, url):
        rows = [a for a in assets if isinstance(a, dict) and a.get('name') == name]
        if len(rows) != 1:
            return None
        a = rows[0]
        if (a.get('browser_download_url') != url or a.get('state') != 'uploaded'
                or type(a.get('size')) is not int or a['size'] <= 0
                or not isinstance(a.get('digest'), str)
                or not re.fullmatch(r'sha256:[0-9a-f]{64}', a['digest'])):
            return None
        return a
    full_asset = matching(prefix + '.zip', full)
    slim = full.removesuffix('.zip') + '-slim.zip'
    slim_asset = matching(prefix + '-slim.zip', slim)
    if (full_asset is None or full_asset['size'] != length or slim_asset is None
            or not 0 < slim_asset['size'] < length):
        return None
    return slim


def metadata(url, *, timeout, accept=None):
    headers = {'User-Agent': 'UltimateLemmingsWebsite'}
    if accept:
        headers['Accept'] = accept
    with urlopen(Request(url, headers=headers), timeout=timeout) as response:
        body = response.read(MAX_METADATA + 1)
    if len(body) > MAX_METADATA:
        raise ValueError('Release metadata exceeds bound.')
    return body


class DownloadHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        try:
            latest = latest_archive(metadata(FEED, timeout=5))
        except (OSError, ValueError, ElementTree.ParseError) as error:
            self.log_error('Mac update feed unavailable: %s', error)
            self.send_response(503)
        else:
            # Sparkle must keep its signed full ZIP. The website prefers the
            # companion fresh-install archive only after its actual GitHub
            # asset metadata matches. Rate limits/outages/missing slim fall
            # back to the already published full enclosure.
            target = latest[2]
            try:
                release = json.loads(metadata(API + 'v' + latest[1], timeout=3,
                                              accept='application/vnd.github+json'))
                target = matching_slim(latest, release) or target
            except (OSError, ValueError):
                pass
            self.send_response(302)
            self.send_header('Location', target)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', '0')
        self.end_headers()

    do_HEAD = do_GET


if __name__ == '__main__':
    with socket.socket(fileno=0) as connection:
        connection.settimeout(10)
        DownloadHandler(connection, ('nginx', 0), None)
