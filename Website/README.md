# Ultimate Lemmix website

Canonical origin: https://lemmings.glasscode.academy

The site uses the existing GenErik DJ static publishing approach on Glasscode.
Its design follows Lemmix: sky, grass, stone, little characters and real captures.
Archivo provides readable text. The actual product logo retains its artwork.
There are no trackers, third-party embeds, contact forms or remote font requests.

## Build and review

1. Run `python3 Website/build.py`.
2. Run `python3 Website/check_site.py`.
3. Run `python3 Website/serve.py`.
4. Open `http://127.0.0.1:4391`.

Normal builds use the Python standard library and committed assets.
Asset preparation requires Pillow, FontTools and Brotli. Its source records live
in `image-provenance.json`. Do not replace genuine captures with mock interfaces.

To update the Duo device renderings after replacing the original captures, run
`python3 Website/render_duo.py --film`. It uses ImageMagick, FFmpeg and the
three device illustrations in `Website/artwork/duo`.

The graphics hero uses one silent video with both views in the same frame.
It stays still until Play, then loops until Pause without moving the divider.
`artwork/capture_graphics_gameplay.swift` renders both from the same local
NeoLemmix simulation. Compile against the matching release's `NxlvKit`
module and dynamic library. Run the tool with the Mac app's Resources folder,
the full path to IchoTolot's `Tower_Of_Training.nxlv`, and an empty output
folder. It checks that the collision masks match and writes 140 paired PNGs.

Encode the PNGs with `ffmpeg -framerate 17 -i atlas-%03d.png -vf fps=34,format=yuv420p -c:v libx264 -profile:v high -crf 13 -preset fast -movflags +faststart -an graphics-gameplay-atlas.mp4`.
Use frame zero as a lossless WebP poster. Update the media hashes in
`image-provenance.json` whenever the footage changes.

The page shell and navigation are in `build.py`. Page bodies are in `content`.
The optional script switches platform screenshots and opens the Game Assets
download agreement. Without JavaScript, the upgrade page shows the same licence
notice and agreement link inline.

## Publication

Use the dedicated deployment scripts in `deploy`. Keep every existing Glasscode
site and game-service endpoint unchanged. Publish a committed site revision and
retain the previous release for rollback. Verify HTTPS, every route, the missing
page status and canonical metadata at the public origin after publication.

Ultimate Lemmix is available on the App Store for iPhone, iPad and Apple TV.
Keep its verified iOS/iPadOS and tvOS Store versions and download URL in `site.json`. The Mac download links
open the existing licence confirmation on the upgrade page, then GitHub's latest
Ultimate Lemmings release. Keep that destination in `mac_release_url` so new Mac
releases do not require changing version-specific links throughout the site.
