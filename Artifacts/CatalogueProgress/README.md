# Level selection fixtures

`CatalogueReviewTests/personalProgressFitsLevelPagesWithoutCoveringActions`
renders these examples offscreen. Each heading shows the source, pack,
level position and personal progress. The test leaves the artwork area
empty and checks each control at its centre.

| Device | Example | Test output |
| --- | --- | --- |
| iPhone | [Not played yet](iphone-not-played.png) | `phone-0.png` |
| Duo | [Finished](duo-finished.png) | `duo-2.png` |
| iPad | [Attempted](ipad-attempted.png) | `ipad-1.png` |
| Apple TV | [Attempted](tv-attempted.png) | `tv-1.png` |

Run the test with `Tools/UITestRunner/run.py` in its default muted,
offscreen mode. The test writes images to `.build/catalogue-review/progress`.
VoiceOver and Siri Remote focus still need checks on physical devices.
