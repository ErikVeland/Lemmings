# Community Playlists

Community Playlists is a 3.0 feature for publishing ordered lists of levels.
Open **Community → Community Playlists** on Mac. On iPhone, iPad, Duo and
Apple TV, open Community and choose **Community Playlists** from the
leaderboards page.

## Publish and play

1. Open a personal playlist.
2. Choose **Share playlist**.
3. Choose **Publish**. The level list and your initials become public.
4. Copy or share the link. On Apple TV, use the playlist code.

The link opens a web preview with the creator's initials, level order and pack
names. The preview can open either app on Mac or iOS. You can also paste the
link or code into **Open link** in the app.

**Follow** adds a playlist to **Following** on this device. Opening it fetches the
current revision. **Save a copy** keeps the full editable list, including missing
levels. Reopen the copy after installing matching data. On mobile and Apple TV,
you can remove a preview-only sequel entry to play the remaining supported levels.
**Play** starts a run with the published order. It keeps a reusable local copy of the
published revision for the playlist runner. The run keeps its own position,
checkpoint and Hot Seat ownership. A creator's later edits affect future runs.

Use **Publish update** to replace the public list at the same link. Use
**Unpublish** to remove it. Saved copies and runs remain playable with matching
data. Use **Report playlist** to report a publication and hide it from your
device. Deleting a player queues removal of that player's publications.

## Level data

The service stores the playlist title, creator initials and up to 100 ordered
level references. Each reference includes the level's engine, catalogue ID,
source revision and display names. Players supply their own game data.
The published list contains no game files, saves, progress, local paths or
Hot Seat rosters.

Mac uses the shared browser for Classic, Lemmings 2, Lemmings 3 and supported
NeoLemmix. Imported Classic data with a path-derived pack ID cannot be published.
On iPhone, iPad, Duo and Apple TV, Classic and supported NeoLemmix use the
existing playlist runner. Lemmings 2 and Lemmings 3 currently open as previews
on those devices. Their general playlist runner needs engine-specific
carry-over support before it can offer Play. The same applies to mixed lists
that contain either sequel. Pack and style availability can vary by device.

## Service and release acceptance

The rankings host serves playlist routes with separate database tables and
per-player publication credentials. Public browsing requires no account.
The owner credential stays in the device Keychain. A creator update or
withdrawal checks the current revision. The host stores credential digests.
The browser preview shows ordered level references and the playlist code.

Review submitted reports on the service host. Back up the database before a
moderation change. Run `python3 moderate_playlists.py --data /var/lib/lemmings-rankings` to list
reports. Add `--remove PLAYLIST_ID` to withdraw a publication.

Use isolated profiles and saves for acceptance. Verify the Mac, iOS and tvOS
flows on real devices. Check an updated list, an offline reopen of a saved run,
a missing or changed pack, Hot Seat handover and both products' link opening.
Test the web preview and app from the deployed host before announcing the
feature. Local service tests and SDK builds do not establish live acceptance.

On 2 December 2026, the production HTTP check published a test playlist,
opened its web preview, updated its revision and withdrew it. It also
verified the rejection of an unauthorised publication and a stale edit.
The temporary publication was removed. Signed app and physical-device
acceptance remain open.

## Golden Path integration

Keep playlist discovery inside Community and publication inside the playlist
editor. Continue remains the primary Home action.

Both 3.0 features extend the hosted rankings router and deployment installer.
Community Playlists uses `/v1/playlists`, `/p/` previews and its own database
tables. Keep those routes and migrations alongside the Golden Path routes.
The Mac app delegate and mobile Community navigation also need a shared merge
review. Resolve the roadmap and platform register together. Regenerate the
English catalogue and source index with `python3 Tools/Localisation/catalogue.py`
after the source merge. A publication uses the existing level identity and
source revision. Golden Path retains its lesson identity, attempt evidence and
voting contract.
