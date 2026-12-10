# Level selection fixtures

These are offscreen outputs of `CatalogueReviewTests/personalProgressAndEngineWarningsFitLevelPagesWithoutCoveringActions`.
They show the layout and label hierarchy without needing level artwork or a saved user profile. The preview is intentionally empty. Some fixtures pair an illustrative engine state with a Classic level title; that is test data, not a change to actual Classic verification.

- `iphone-not-played.png`: unchanged engine does not add a line.
- `duo-finished.png`: the recorded win is personal progress.
- `ipad-attempted.png`: a test engine warning appears below personal status.
- `tv-attempted.png`: the two statuses stay distinct at TV size.

Run the test through `Tools/UITestRunner/run.py` with muted audio and offscreen windows. These frames do not represent physical-device or Siri Remote acceptance.
