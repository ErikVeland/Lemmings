# Ultimate Lemmix and Ultimate Lemmings website

Canonical origin: https://lemmings.glasscode.academy

The static site runs on Glasscode. Ultimate Lemmix starts at `/` and
Ultimate Lemmings starts at `/lemmings`. The header links to both games.
Each product page uses its own logo, artwork and screenshots.
There are no trackers, third-party embeds, contact forms or remote font requests.

## Build and review

1. Run `python3 Website/build.py`.
2. Run `python3 Website/check_site.py`.
3. Run `python3 Website/serve.py`.
4. Open `http://127.0.0.1:4391`.

Normal builds use the Python standard library and committed assets.
Asset preparation requires Pillow, FontTools and Brotli. Its source records live
in `image-provenance.json`. The Duo Desk Clock illustration is labelled as a
product mockup. The screenshot gallery uses app captures and renders.

The page shell and navigation are in `build.py`. Page bodies and screenshot
details are in `content`. Browsers that support view transitions move between
the two product pages in steps. The page respects the reduced-motion setting.
Without JavaScript, the product links still work, and the gallery links
directly to the additional screenshots. The upgrade page shows the Game Assets
download agreement inline.

## Publication

Use the dedicated deployment scripts in `deploy`. Keep every existing Glasscode
site and game-service endpoint unchanged. Publish a committed site revision and
retain the previous release for rollback. Verify HTTPS, every route, the missing
page status and canonical metadata at the public origin after publication.

The app remains a release candidate. A live website is not App Store approval.
Use the stable support, privacy, privacy choices and accessibility routes in
App Store Connect only after those public URLs pass verification.
