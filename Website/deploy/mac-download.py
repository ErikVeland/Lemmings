"""Redirect to the newest full Ultimate Lemmings archive in the Mac update feed."""

from http.server import BaseHTTPRequestHandler
import re
import socket
from urllib.request import urlopen
from xml.etree import ElementTree

FEED = 'https://raw.githubusercontent.com/ErikVeland/Lemmings/main/appcast.xml'
VERSION = '{http://www.andymatuschak.org/xml-namespaces/sparkle}version'
ARCHIVE = re.compile(
    r'https://github\.com/ErikVeland/Lemmings/releases/download/'
    r'v[0-9]+(?:\.[0-9]+)+/UltimateLemmings-[0-9]+(?:\.[0-9]+)+-build([0-9]+)\.zip'
)


def latest_archive(feed):
    candidates = []
    for item in ElementTree.fromstring(feed).findall('./channel/item'):
        enclosure = item.find('enclosure')
        url = enclosure.get('url', '') if enclosure is not None else ''
        match = ARCHIVE.fullmatch(url)
        if match and item.findtext(VERSION) == match[1]:
            candidates.append((int(match[1]), url))
    return max(candidates)[1]


class DownloadHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        try:
            with urlopen(FEED, timeout=5) as response:
                target = latest_archive(response.read(1024 * 1024))
        except (OSError, ValueError, ElementTree.ParseError) as error:
            self.log_error('Mac update feed unavailable: %s', error)
            self.send_response(503)
        else:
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
