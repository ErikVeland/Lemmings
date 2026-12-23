# About and supporter recognition

The Mac About page uses the shared stone tabs, bitmap labels and game page
navigation. About, Version history and Contributors share the coffee action at
the bottom-right. Back keeps the initial focus.

Select **Play cracktro** on the About tab to start the intro. **Back** stops
the intro and returns to About. The intro uses the menu music settings.

## Version history

`Scripts/bundle-about.py` builds an offline history for each product. The
installed release comes first. Select an older version to read its notes.

- Ultimate Lemmings uses the entries in `appcast.xml` in feed order. The
  installed build's release notes take precedence over its feed entry.
- Ultimate Lemmix uses the current release notes and the earlier versions in
  [the Lemmix archive](../Resources/About/UltimateLemmixHistory.md). When a
  version ships, add its public notes to the top of the archive. Use one
  `# Ultimate Lemmix` heading with the version number for each release.

## Contributor list

The app fetches `https://glasscode.academy/lemmings-api/v1/contributors.md`
when About opens. The collector reads `/opt/lemmings-telemetry/contributors.md`
on each request. Editing that UTF-8 Markdown file updates credits without an app
release or service restart. The installer seeds a missing file and preserves an
existing file. Keep the file below 64 KiB. Separate paragraphs and headings with
blank lines. Use headings and plain names. Links display their labels, without
navigation or embedded HTML.

The transgender and Palestinian flags sit beside Erik Veland's name in the
About overview and bundled contributor list. The Macintosh menu faces and
the compact fallback draw both flags as two-cell colour glyphs. Do not publish
flags in the live list until the installed apps have these glyphs.

The last successful list stays in local preferences. If delivery fails, the
page retains that list, shows Offline and offers Retry. A bundled list supplies
credits before the first successful request. Closing About cancels its request.
This public credit request sends no game profile or telemetry credentials.

The endpoint was deployed to GlassCode on 2026-10-19 with explicit approval for
the backed-up source replacement and service restart. The preceding source is
at `/var/backups/lemmings-telemetry/20261019T070111Z-about/server.py` on the host.
The Markdown file is `/opt/lemmings-telemetry/contributors.md`.

The initial opted-in supporter credits were published on 2026-10-19. The prior
Markdown is retained at
`/var/backups/lemmings-supporters/20261019T084206102238Z-initial-credits/contributors.md`.
Internal and public HTTPS checks returned the exact prepared Markdown with the
expected content type, no-store and nosniff headers. The separate private ledger
passed its root ownership and `0700` directory/`0600` file checks. The saved-total
health check passed. This content update required no service replacement or restart.

## Scoring and music credits

About → Contributors credits Eric Lang for the scoring system. The app adds
this section if an older list omits it. Only the server response goes into
the cache. The app builds the music section on each device and updates it
when the installed music libraries change.

On Mac, scroll past the supporter list to see the music credits. On iPhone,
iPad, Duo and Apple TV, short lists appear in the same place. For larger
libraries, select Music in Contributors. Select a soundtrack to see its
artists and tracks. Back returns to that soundtrack in the index.

The list groups tracks by game, version and artist. Each catalogue entry
must have a readable playback file. A preserved source file alone does not
qualify. The list includes active and bundled music, Lix, installed packs
and catalogued soundtracks in Application Support. It keeps the licence
with the artist when the catalogue supplies one. The Macintosh bank must
pass the player's manifest check. Intro modules use the artist and title
from the filename.

For versions without artist tags, the following sources identify the musicians.

- Amiga releases use the [original manual](https://www.dosdays.co.uk/media/games/lemmings/Lemmings%20-%20Manual.pdf#page=18),
  [Tim Wright's account of the demo](https://www.squareenixmusic.com/features/interviews/timwright.shtml)
  and the credits for [Oh No!](https://www.mobygames.com/game/684/oh-no-more-lemmings/credits/amiga/),
  [Holiday Lemmings](https://www.vgmrush.com/artist.php?id=6),
  [The Tribes](https://www.mobygames.com/game/1603/lemmings-2-the-tribes/credits/amiga/)
  and [The Lemmings Chronicles](https://www.mobygames.com/game/1752/the-lemmings-chronicles/credits/amiga/).
- The Macintosh releases use the music credits in the Classic, Oh No!
  and Xmas game resources.
- Console releases use the credits for [Lemmings on PlayStation](https://www.mobygames.com/game/12725/lemmings-oh-no-more-lemmings/credits/playstation/),
  Lemmings 3D on [PlayStation](https://www.mobygames.com/game/2926/lemmings-3d/credits/playstation/)
  and [Saturn](https://www.mobygames.com/game/2926/lemmings-3d/credits/sega-saturn/),
  and [Tim Follin's PS2 and PSP credits](https://www.mobygames.com/person/56818/tim-follin/credits/).

The [source audit](MusicSourceAudit.md) identifies Paul999's VGM capture
for the arcade Clear cues and Zophar's Domain as the archive for PC Engine CD
and Game Boy Color. The list labels these roles explicitly. The numbered
tracks lack a verified match to individual musicians. Loose audio files
without catalogue entries or intro credits do not appear.

## Support

The coffee button opens `https://buymeacoffee.com/generik`. Opening the link does not
establish a donation or award a badge.

Home also offers Donate beside its other footer actions on Mac, iPhone, iPad
and TV. It remains enabled without an installed game catalogue. Mac and iOS
open the same destination as About. TV shows a QR code and the address, with
Back returning to Home. iOS uses that page if it cannot open the browser.
The shared Home covers Classic, Lemmings 2 and Lemmings 3.
The QR page chooses a whole-pixel scale that keeps the code and Back together.
Opening it on TV preserves the initial library load.

## Donation tracking proposal

The chosen policy is **opt-in public names and ranking, private amounts**.
The Markdown list preserves server order. Donation sorting must occur privately
on the server before names are published.

Manual supporter records live in `/var/lib/lemmings-supporters/manual-supporters.json`
on the host. The directory is root-only and the ledger has mode `0600`.
It retains reported currency amounts, creator-confirmed consent and the recorded
conversion basis. The public Markdown contains only opted-in display names.
The bundled fallback keeps the same order.

The initial manual entries use reported gross amounts converted to AUD with
the [RBA reference rate](https://www.rba.gov.au/statistics/frequency/exchange-rates.html)
on the recognition date. Their donation dates were not
provided. Freeze that rate per entry, round to AUD minor units with half-up
rounding, and sort descending with a case-insensitive name tie-break.
Reconcile refunds and corrections manually. These notification records do not
verify provider identities or grant profile badges.

Buy Me a Coffee supports `donation.created` and `donation.refunded` webhooks.
Its [webhook documentation](https://help.buymeacoffee.com/en/articles/15743173-how-to-setup-and-use-buy-me-a-coffee-webhooks)
specifies HMAC-SHA256 verification over the raw request body and a unique event
ID. A separate supporter service should validate signatures, ignore test events,
deduplicate deliveries and adjust totals for refunds. Keep its signing secret
and donation ledger on the server, separate from anonymous play counts.

Aggregate donations by the provider's stable supporter identity. Compare integer
minor-unit amounts in a common currency with a recorded conversion policy.
Publish only opted-in display names, sorted by the resulting net total. Never
publish email addresses, payment IDs, amounts or claim secrets in the Markdown.
Use a stable tie-break so equal totals do not reorder with every refresh.

A private claim code or authenticated account link must connect a verified
supporter to the chosen game profile. A display-name match and a click on the
coffee button are insufficient. The app can then receive a verified entitlement
for a persistent pixel badge and a once-only Home celebration. Honour reduced
motion and reduced flashes, keep the effect silent, and leave all Home targets
usable. Store an acknowledgement so every launch does not repeat the effect.

Automated donation ranking, claims, badges, confetti and fireworks are not yet
implemented. They need the creator's webhook configuration and a private identity
link. The current Markdown route supports a manually maintained opt-in ranking.
All three platforms share the count backup store.

## Count recovery

The Mac Privacy reset uses the shared ARE YOU SURE? page, with Back focused.
Reset stores the preceding local count dictionary before clearing it. Restore
previous counts consumes that backup and adds counts earned since the reset.
Neither operation uploads counts or changes the global total. iOS and TV already
require confirmation and now use the same backup store, but their pages do not
yet expose Restore previous counts. The feature applies to counts from Classic,
Lemmings 2 and Lemmings 3, including solo and Hot Seat attempts.

## Validation

The arm64 Mac source compiles. `TEST_SCOPE=about` in
`Scripts/run-app-integration-tests.sh` runs through the default muted, offscreen
UI runner. It checks all three tabs at three page sizes, action bounds and hit
targets, the server cache and offline fallback, cancellation, confirmed reset,
recovery with newer rescues and a second recovery attempt. Fourteen captures
cover the tabs, reset confirmation and available/consumed recovery states.
Representative captures were visually inspected. The collector's six tests and
the published-history generation checks pass. Public HTTPS delivery returns the
exact deployed Markdown with `text/markdown; charset=utf-8`, `no-store` and
`nosniff` headers. The existing saved-total endpoint also passes its health check,
with 50,020 before and after the restart. Physical VoiceOver navigation and
browser opening were not exercised by the automated checks.

The Home donation checks verify Mac mouse, keyboard and accessibility actions
at three sizes, with callbacks substituted for browser opening. The muted,
windowless `LemmingsMobileMenuAudit --book-home` check passes 120 captures,
including Donate, footer scrolling and Duo hinge/camera clearance.
`--support` passes 54 phone, tablet and TV captures. It checks Home targets and
decodes the rendered QR preview at each interface size. Representative Mac,
phone, Duo and TV captures were visually inspected. iOS and tvOS GameArt/UIKit
modules compile.
Physical touch, remote focus, camera scanning and browser opening remain
manual checks.
