# Port Ultimate Lemmings to another platform

This guide is for developers who want to bring Ultimate Lemmings or its
engines to a new platform. Independent forks, contributions and ports are
welcome. The original software and associated original documentation are
[MIT-licensed](../LICENSE). Third-party code and all third-party game assets
retain their own terms; see [THIRD_PARTY_NOTICES](../THIRD_PARTY_NOTICES.md).
Neither the source licence nor a fork gives permission to distribute commercial
Lemmings games, music, graphics, levels, fonts or other third-party material.

## 1. Establish a reference build

The maintained implementations target macOS, iOS, tvOS and visionOS. The
package uses Swift 6 and Apple SDKs; the current package as a whole is **not**
a confirmed Linux, Windows, Android or web build. Do not begin by translating
the entire codebase or trying to run the Apple app unchanged.

On a Mac, obtain the repository and establish the reference:

```sh
git clone https://github.com/ErikVeland/Lemmings.git
cd Lemmings
git rev-parse HEAD
xcode-select -p
swift --version
python3 Tools/RepositoryMaintenance/check.py
zsh Scripts/run-source-tests.sh
```

Record the commit, SDK, toolchain, passing tests and explicit exclusions.
[DeveloperHandover](DeveloperHandover.md) explains the isolated source snapshot
and test runner. No Apple signing account, private game data or production save
is necessary for the source gate. The source gate is not a release certificate.
Despite its name, `Scripts/run-portable-tests.sh` builds Darwin dynamic libraries
and does not prove non-Apple portability.

## 2. Keep the four engines separate

| Game | Entry points in `Sources/NxlvKit` | Content and reference |
| --- | --- | --- |
| Classic / Oh No! / Holiday | `ClassicDOSSimulation.swift`, `ClassicDOSReplay.swift` | Classic native archives and level data, [Classic completion](ClassicCompletion/README.md) |
| Lemmings 2: The Tribes | `Lemmings2Runtime.swift`, `Lemmings2Level.swift`, `Lemmings2ReplayWitness.swift` | Tribe data, skills and physics, [L2 completion](Lemmings2Completion/README.md) |
| Lemmings 3: The Chronicles | `Lemmings3Runtime.swift` and L3 data readers | Native tribe/tool rules and campaign state, [campaign completion](CampaignCompletion/README.md) |
| NeoLemmix | `NeoLemmixSimulation.swift`, `NxlvRenderer.swift` | NXLV levels/styles and the [pinned compatibility reference](1.7Roadmap.md) |

See [Architecture](../ARCHITECTURE.md) and [Sequel interpreters](SequelInterpreters.md).
A file extension alone does not determine an engine. Retain the source
engine family, content identity and revision in catalogue and save records.
Do not substitute Classic rules for the sequel or NeoLemmix simulation.

Start with a headless engine executable. Preserve simulation tick scheduling,
skill admission, terrain collision masks, release rates, time limits, object
triggers, rescue objectives and replay order. Display cadence must not advance
simulation differently. Make fixed inputs produce the same state and outcome
as the reference build, including on pause, rewind, restore and repeat runs.

## 3. Separate the simulation from host services

The target boundaries are declared in [Package.swift](../Package.swift). Build
the necessary subset first; the current root package includes Apple targets
and a macOS Sparkle dependency.

| Module | Porting strategy |
| --- | --- |
| `NxlvKit` | Reuse decoders, simulation, replay and deterministic state. Extract or abstract platform-bound primitives. |
| `LemmingsAppCore` | Reuse catalogue, records, profiles, recovery and storage contracts where portable. Replace the host imports and network/account integrations. |
| `LemmingsMobileCore`, `LemmingsTVCore` | Adapt shared session, controller and layout decisions. Do not import UIKit/UIKit-linked shell code into a headless target. |
| `LemmingsGameArt`, `LemmingsMobileUI`, `LemmingsTVUI`, `LemmingsLocal` | Reference one common UI and input model. Implement target-native views and rendering rather than copying Apple-only view lifecycle. |
| `LemmingsAudio` | Preserve cue selection, fades, tempo behaviour, volume and layering; provide a target-native audio backend. |
| `LemmingsDiorama`, visionOS app | Optional later 3D presentation on top of the same simulation, with platform-appropriate scene and spatial audio. |

The audit of `Sources/NxlvKit` confirms Apple-specific imports: CoreGraphics,
ImageIO, CoreText, CryptoKit, Compression, UniformTypeIdentifiers, Darwin and
os logging. Examples include `NxlvRenderer.swift`, `LixArtwork.swift`,
`NeoLemmixSpritePixels.swift`, `ZipArchive.swift`,
`ClassicDOSReplay.swift` and `DeviceEffectResources.swift`. Start by creating
small host interfaces for pixel buffers, image loading, fonts, compression,
hashing, file I/O and logging. Foundation and Swift support vary by target.
Use identical hash algorithms and canonical inputs, not placeholder digests.
Verify layout, transparency and pixel sampling separately from collision.
Avoid adding platform branches to individual skill rules.

**Suggested host backends (not implemented or tested here):** Linux/Windows
native Swift toolchain plus a portable window/input/audio layer, for example
SDL; Android native or JNI host; browser/Wasm with an explicitly compatible
Swift build or separately translated engine and Canvas/WebGL/WebAudio.
Choose backend, packaging and dependency licences for the target. Port one
engine and run headless tests before committing to a complete frontend.
No console SDK integration or approval is currently provided.

## 4. Import resources without redistributing commercial data

Ultimate Lemmix shares the engines with Ultimate Lemmings and selects permitted
default assets or player-supplied resources. Follow
[Ultimate Lemmix](UltimateLemmix.md) and the [architecture](../ARCHITECTURE.md).
The import boundary is in
[`Sources/LemmingsAppCore/Import`](../Sources/LemmingsAppCore/Import), notably
`OwnedResourceLibrary.swift`, `OwnedGameLibrary.swift`,
`OwnedContentIdentity.swift`, `GameAssetPack.swift` and `ClassicSourceIdentity.swift`.

New ports should begin with synthetic test levels or separately permitted
resources, then support users importing data they own. Retain file identity,
hash and manifest checks, path traversal and archive validation. Keep code,
entitlements, trusted metadata and engine verification evidence independent
of imported resource folders. Never execute imported DOS or other legacy
binaries. Do not package ignored `Sources/Ports`, `Sources/Music` or
`Content/` material without the appropriate rights. MIT does not change the
rights or terms of the game's assets. Preserve applicable attribution and
third-party licence notices when distributing a derivative.

## 5. Implement the presentation and input

Begin with a 2D pixel viewport and a native or portable input loop. Translate
mouse, touch, keyboard and controller events into the existing engine command
model. Keep selections and gestures in the presentation layer. Simulation
ticks and command timestamps remain deterministic, irrespective of screen
refresh rate and platform. Retain both original and modern behaviour options,
shared progress identity, Hot Seat ownership and recovery rules.

Use the existing Apple renderer as a visual reference; do not alter level
collision to make a picture look better. Preserve integer pixel scale,
scrolling, zoom, safe areas, aspect adaptation, icon readability and accessible
controls. Provide a separate, tested audio sink. Reuse modelled events and
music transitions; do not let audio decoding or GPU uploads stall input.
Start with a mute/offscreen mode before installing audio and native windows.

## 6. Verification milestones

1. **P0: Headless host.** The isolated engine/model target compiles and
   deterministic synthetic tests run without Apple frameworks or owned data.
2. **P1: Replay parity.** Compare the same inputs, tick counts, end conditions,
   saved lemmings and canonical state digests with the pinned Apple baseline.
   Relevant tests are under [Tests/NxlvKitTests](../Tests/NxlvKitTests),
   [Tests/PortableTests](../Tests/PortableTests),
   [Tests/ModernEngineTests](../Tests/ModernEngineTests) and engine-specific suites.
3. **P2: First playable level.** Input, viewport, skill assignment, timing,
   terrain and result screens work with a permitted fixture. Verify screenshots
   at the actual target resolution and controller/touch/keyboard input.
4. **P3: Each engine and catalogue.** Repeat P1 and P2 for Classic, L2, L3 and
   NeoLemmix. Exercise exact data/import formats, real owned levels and valid
   level-specific replays where available. Record gaps rather than claiming
   complete compatibility from successful imports or a single level.
5. **P4: Shared user experience.** Personal completion and engine verification
   remain distinct. Check per-profile and Hot Seat ownership, compatible save
   and replay formats, recovery checkpoints, filters and campaign unlocking.
   Prioritise data protection and accessibility; never use production saves.
6. **P5: Platform acceptance.** Verify performance, audio continuity, visual
   controls, focus/navigation, accessibility and actual devices. Check legal
   distribution, third-party notices and platform packaging requirements.

Keep every new regression isolated, offscreen and muted unless explicitly
doing a visual or audio acceptance check. Record exact command, toolchain,
platform, commit, pass/fail/skip counts, fixture identity and output digests.
Do not confuse a solved level with proof of original-engine fidelity or a
compilation with release readiness.

## 7. Contribute a port

Open a [GitHub issue](https://github.com/ErikVeland/Lemmings/issues) describing
the target, toolchain, proposed host backend, intended engine scope and
licensing plan. Link a public fork or draft pull request, start with P0, and
submit focused changes that benefit shared engines without breaking original
Apple behaviour. Keep platform-specific code in its own target or package.
Do not combine the separate product release branches or create unofficial
packages using the original project signing identities.

Reference [AGENTS.md](../AGENTS.md), [DeveloperHandover](DeveloperHandover.md),
[Architecture](../ARCHITECTURE.md), [PlatformFeatureParity](PlatformFeatureParity.md)
and [ReleaseScope](ReleaseScope.md). Share the exact regression evidence and
remaining work in the pull request. If you simply want to experiment with a
new platform, the MIT source licence permits that; independently acquire
permission for any third-party resources that you distribute.
