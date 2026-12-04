# S1 · `drive.file` access across the three OAuth clients

Dec 3, 2026 · M1.1 · **Result: shared. No Drive picker needed.**

**Question.** With only the `drive.file` scope, can a file created through one OAuth client (e.g. the macOS Desktop client) be read through another (Android, iOS) in the same Cloud project? If access were per client, each device would see only its own files.

**Finding.** Access is per Cloud project. All three clients see the same files:

- The Mac (Desktop client) created `JournalPlan/` and `JournalPlan/devices/mac-18edb85a.json`.
- The phone (Android client) found the existing `JournalPlan/devices` folder, read the Mac's file and added `android-1cbceff2.json`.
- The iPad (iOS client) did the same and added `ipad-ad90dfc8.json`; its Drive check listed all three.
- `integration_test/drive_devices_check_test.dart`, run on the Mac afterwards, found **exactly one** `JournalPlan` folder in My Drive and all three device files.

**Also seen.** On first launch the phone was already signed in: Android's lightweight sign-in found the Google account, and `authorizationForScopes(drive.file)` returned a token without a consent screen, presumably because the grant had already been made for this project from the Mac. The iPad showed the normal sign-in sheet.

**Consequences for the build.**
- The sync engine (M1.6) can find everything by path from `JournalPlan/`; no folder id needs to be handed between devices.
- `ensureFolder` already guards the one remaining race (two devices creating the same folder at the same moment): everyone settles on the oldest folder by `createdTime`.

**Fallback not needed:** storing a folder id in `appProperties` and opening it once per device through the Drive picker.
