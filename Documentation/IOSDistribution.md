# iOS distribution

## Ultimate Lemmix 3.3, 17 December 2026

[AltStore Classic](https://raw.githubusercontent.com/ErikVeland/Lemmings/main/altstore.json)
lists [build 134](https://github.com/ErikVeland/Lemmings/releases/download/ultimate-lemmix-3.3-build134-ios/UltimateLemmixIOS.ipa) for iOS 16 or later.
The public IPA matches the signed Apple upload. The app and widget are
unencrypted. The download contains 73,938,189 bytes.
SHA-256 is `17f074722b212ba2f784820a1994c479e9c17b4e690163b7f9d007579cfb7460`.
Installation, refresh and updates on physical devices remain unverified.

## Ultimate Lemmix 3.2.1, 15 December 2026

[AltStore Classic](https://raw.githubusercontent.com/ErikVeland/Lemmings/main/altstore.json)
lists [build 133](https://github.com/ErikVeland/Lemmings/releases/download/ultimate-lemmix-3.2.1-build133-ios/UltimateLemmixIOS.ipa) for iOS 16 or later.
The public IPA matches the signed Apple upload. The app and widget are
unencrypted. The download contains 75,610,824 bytes.
SHA-256 is `535bc644455f082c777c1a3cd19006b029eab22bd9a8a88a5b948c2480b5a703`.
Installation, refresh and updates on devices remain unverified.

## Ultimate Lemmix 3.2, 14 December 2026

The [AltStore Classic source](https://raw.githubusercontent.com/ErikVeland/Lemmings/main/altstore.json)
offers [build 131](https://github.com/ErikVeland/Lemmings/releases/download/ultimate-lemmix-3.2-build131-ios/UltimateLemmixIOS.ipa)
for iOS 16 or later. The public download matches the signed IPA submitted
to Apple. Both the app and widget are unencrypted. The IPA contains
75,450,690 bytes. Its SHA-256 is `e9600ed7d5ddc0f21899eae36bac153311fb6056dbf908f76253c433030abf54`.

The source retains previous versions. Device installation, re-signing,
refresh and updates remain unverified. The listing does not establish
acceptance by another catalogue or marketplace.

## Historical Ultimate Lemmings mobile releases

Mac 2.4.1 build 105 was published on
3 November. iOS 2.4.1 build 44 and tvOS 2.4.1 build 19 were uploaded to Apple
on 4 November with stable Xcode 27.1 and production CloudKit profiles. Apple
accepted both uploads. Both builds are Waiting for Review in TestFlight. iOS
retains Lemmings and iOS Private Beta. TV retains TV Private Beta. Automatic
tester notification remains enabled for both beta submissions.
See the [2.4.1 mobile delivery receipt](ReleaseReadiness/2.4.1-build105/MobileDelivery/delivery.json).
Store review and public mobile availability remain separate milestones.

AltStore Classic's 2.4 source and release asset were checked on 1 November.
Evidence for the other sideloading channels was last checked on 25 October.
AltStore Classic still offers the 2.4 build 39 IPA from the existing v2.4 GitHub
release. Its source update and public asset digest are recorded in the
[publication receipt](ReleaseReadiness/2.4-build104/altstore-publication.json).
ZIP integrity, bundle identity, minimum OS and unencrypted app/widget binaries
were checked locally. Device installation and re-signing remain unverified.

The owner requires distribution across iOS sideloading stores. Treat each active
store as release work. A compatible source, a downloadable IPA, a catalogue
listing and a verified device installation are separate milestones.

All channels in this register are priority 4 in the
[release schedule](ReleaseSchedule.md), after Mac, iOS and tvOS. Complete their
onboarding and cut their releases in that order. Pending store work must not
delay the higher-priority platforms.

## Legacy Ultimate Lemmings release

AltStore Classic offers **2.4 build 39**, published on 1 November. The live
[source](https://raw.githubusercontent.com/ErikVeland/Lemmings/main/altstore.json)
and GitHub release asset were verified after publication. The
[IPA](https://github.com/ErikVeland/Lemmings/releases/download/v2.4/UltimateLemmingsIOS.ipa)
is 1,992,975,997 bytes with SHA-256:

```text
05a76780e34b5c442089dbc63091271c3cf953b0b406a7e1ce816645755c8179
```

The [publication receipt](ReleaseReadiness/2.4-build104/altstore-publication.json)
records the public source hash and GitHub asset digest. The source retains
build 33 and earlier versions.

The [IPA validation](ReleaseReadiness/2.4-build104/altstore-verification.json)
records the app, widget, bundle versions, minimum OS, encryption state, archive
integrity and App Store export signing data. Re-signing, device installation,
iCloud and Game Center remain unverified on a physical device. TestFlight Beta
Review is separate from marketplace notarisation.

## Coverage and next actions

The entries below describe project evidence, not a claim that we have audited
every store account. No submission receipts or live catalogue links for the
other stores were found in the release records reviewed on 25 October.

| Channel | Current project evidence | Next action and completion evidence |
| --- | --- | --- |
| AltStore Classic | Live source and released IPA verified. Device install remains open. | Install, launch, refresh and update on a supported device. Retain the client/OS version and result. |
| SideStore | Its [official documentation](https://docs.sidestore.io/docs/advanced/app-sources) accepts the existing AltStore source. | Verify source import, installation, refresh and update. Track the community catalogue separately. |
| Feather | Its [official site](https://feather.khcrysalis.dev/) supports AltStore sources and IPA import. | Verify import, signing, installation and update using the existing source. Record widget handling and the signing capabilities. |
| SideStore Community Source | [Submission guidelines](https://github.com/SideStore/Community-Source#readme) exist. No accepted listing is recorded. | Prepare device screenshots, icon, metadata, entitlements and requested download hash. Submit through its documented contribution route and retain the accepted listing. |
| AltStore PAL | No marketplace connection, notarisation or Alternative Distribution Package receipt is recorded. | Follow the PAL sequence below, then verify the published source and installation. |
| Aptoide / AppArena | [iOS submission](https://docs.connect.aptoide.com/docs/ios-app-submission) uses Aptoide Connect and App Store Connect, with separate marketplace tokens. No submission is recorded. | Register the app, connect both marketplaces, provide the notarised build and required metadata, and retain review decisions and live listings. |
| Epic Games Store | [Distribution](https://store.epicgames.com/en-US/distribution) and [mobile content requirements](https://cdn2.unrealengine.com/epic-games-store-content-guidelines-f8accc43356e.pdf) are documented. No submission is recorded. | Establish publisher access, confirm current iOS onboarding, provide the notarised build and required store assets, and verify a live listing. |
| Skich Store | [Store policy](https://skich.app/trust-safety) describes developer eligibility. No submission is recorded. | Complete publisher onboarding and the store's current game submission requirements. Retain acceptance and a live listing. |
| Onside | Its [developer service](https://developer.onside.io/) and [console documentation](https://docs.onside.io/console) describe iOS publishing. No submission is recorded. | Establish console access, connect the app and submit its notarised build and metadata. Verify the listing and installation. |
| appdb | [Official publishing](https://appdb.to/news/529) is available through its Publisher Area. No project listing is recorded. | Verify developer ownership, submit the canonical IPA and metadata, and retain the approved listing. |
| Signulous | [Custom IPA upload](https://www.signulous.com/) is documented. No catalogue listing or device acceptance is recorded. | Verify installation from the canonical IPA. Establish its separate catalogue submission route before claiming store availability. |
| Sideloadly | [IPA installation](https://sideloadly.io/) is documented. This is an installer route. | Verify the canonical IPA's installation, launch, refresh and update. |
| LiveContainer | [IPA import](https://github.com/LiveContainer/LiveContainer#installing-apps) is documented. This is a container route. | Verify launch, saves, file import and updates. Record extension and Apple-service limitations before claiming compatibility. |
| Scarlet, ESign, GBox, KSign, TrollStore and other installers/catalogues | No project-specific source, submission or device evidence is recorded. | Confirm each current official distribution route, source schema and supported OS before preparing an adapter or claiming support. Test the canonical IPA where supported. |
| mobivention | Its [marketplace description](https://mobivention.com/presse-en-2/mobivention-app-marketplace-successfully-launched/?lang=en) focuses on business distribution. No project listing is recorded. | Confirm whether a public consumer game is eligible. Record an explicit eligibility decision. |
| Setapp Mobile | [Discontinued on 16 February 2026](https://support.setapp.com/hc/en-us/articles/25494771202716-Setapp-Mobile-sunset). | Retain this closure as the reason no submission proceeds. |

This inventory is open. Add newly identified stores with an official developer
route, an evidence-backed state and a next action. Record unavailable or
ineligible channels explicitly.

## AltStore PAL sequence

Use the [official PAL distribution instructions](https://faq.altstore.io/developers/distribute-with-altstore-pal).

1. Register the App Store Connect Developer ID through AltStore's REST API.
2. Add the returned marketplace token in App Store Connect and select this app.
3. Configure marketplace notifications or retain a manual build-processing step.
4. Submit the app for Apple notarisation, or retain its qualifying App Store approval.
5. Obtain the processed Alternative Distribution Package from AltStore.
6. Host the complete package with its directory hierarchy and file bytes intact.
7. Publish and verify a PAL source using the notarised package's actual identifiers.
8. Enable [source discoverability](https://faq.altstore.io/developers/source-discoverability) and verify the resulting listing.
9. Verify installation and update on a supported physical device.

Keep PAL metadata in a separate source from `altstore.json`. Do not add a
marketplace identifier to the Classic source: SideStore warns that notarised
source fields can prevent a Classic source from being added. A TestFlight IPA
cannot substitute for an Alternative Distribution Package.

The account connection, notarisation and package-hosting steps have no retained
completion evidence. Do not describe this as waiting for Apple until there is
an actual submitted notarisation request.

## Release requirements

Keep the source, issues and downloads in `ErikVeland/Lemmings`. Keep `main` as
the default branch and preserve the stable Classic source URL. Publish additional
download-only releases without replacing the latest app release.

For each app release, complete this work in the priority-4 queue after the
higher-priority platform deliveries:

1. Publish the unencrypted IPA on the canonical app release.
2. Validate all contained app and extension identities, minimum OS and permissions.
3. Verify the public file size and complete download SHA-256.
4. Prepend the version to the source and retain existing versions.
5. Update each accepted catalogue and marketplace, using its required package.
6. Record each channel's version, listing URL, submission identifier and actual state.
7. Retain install/update results and explicit limits for each tested client.

For device acceptance, check Classic, The Tribes and Chronicles launch and save
recovery, Hot Seat Ready handovers, and retry/continue controls. Record widget
installation, calendar access, iCloud and Game Center separately. All automated
checks must remain headless and muted under the repository's test rules.

Use the existing release metadata and artwork as submission inputs. Read
[third-party notices](../THIRD_PARTY_NOTICES.md) and the
[handover dependencies](HandoverDependencies.md) before completing any store's
content-ownership declarations. A native source-code licence does not establish
rights to the bundled game data.

## Support purchases

Ultimate Lemmix offers checkout on iPhone and iPad. The coffee is a one-time
non-consumable purchase. It adds a gold mug to Home. Monthly Support is a
one-month auto-renewable subscription. It adds a new pixel-art postcard to Home
each calendar month. The App Store supplies the prices. Mac and Apple TV Store
builds can display and restore the same rewards.

Both purchases include optional name recognition in About → Contributors.
After purchase, supporters can email the in-app support address with the name
they want listed. Do not list anyone who has not opted in. StoreKit does not
provide a supporter name or publish one automatically.

| App Store Connect product ID | Product type |
| --- | --- |
| `academy.glasscode.ultimatelemmix.support.coffee` | Non-consumable |
| `academy.glasscode.ultimatelemmix.support.monthly` | One-month auto-renewable subscription |

1. For local testing, select `Apps/UltimateLemmixIOS/SupportPurchases.storekit`
   in the Run options for the Ultimate Lemmix iOS scheme.
2. Test purchase, cancellation, pending approval, restore, refund, subscription
   expiry and a calendar month change. Use StoreKit Test or an App Store sandbox
   account.
3. In App Store Connect, configure both products for Ultimate Lemmix. Set the
   production prices and select the storefronts.
4. Include both products in the App Review submission. Point the reviewer to the
   mug on Home. Explain that the postcard changes monthly and the rewards
   restore on other devices with the same Apple Account.

The local StoreKit configuration uses sample prices.
