# Sync format, version 1

Dec 9, 2026 · M1.6 · How JournalPlan stores your data in Google Drive.

Drive holds plain, readable files. The database on each device is a fast copy built from them. If the app disappeared, every entry would still be readable in Drive.

## Folder layout

```
JournalPlan/
  settings.json                         habit library
  2026/
    days/2026-12-03.json                to-dos, habit checks, mood, gratitude
    weeks/2026-W49.json                 the week's top 3 and habits
    journal/2026-12-03.md               journal entry (Markdown)
    journal/2026-12-03.conflict-1a2b3c4d.md   another version, kept after a sync conflict
  devices/                              left from spike S1; ignored by sync
```

- Files go under the year of their date. Weeks go under their ISO year, so `2027-W53` sits in `2027/`.
- The app finds files by path from `JournalPlan/`. A file with the right name in another folder (`JournalPlan-test/`, a copy) is ignored.
- The app never deletes a file in Drive. A deleted item stays in its file as a *tombstone*; a cleared journal entry keeps its file with an empty body.

## Items and stamps

Everything that can change on its own is an **item**. Each item carries:

| Key | Meaning |
| --- | --- |
| `id` | UUID. To-dos and habits get a random UUID v7. Things that are "one per day" or "one per week" (a day's journal, a habit's check on a day, a week, a habit chosen for a week) get a UUID v5 made from the date or week, so two devices create the *same* item instead of two. |
| `updatedAt` | When it was last changed, as a **hybrid logical clock** stamp: `2026-12-03T10:00:00.000Z-0000-mac-1a2b` = UTC time, a 4-digit hex counter, the device id. Stamps compare as plain text. A device's clock never goes behind a stamp it has seen, so a phone whose clock runs fast can't make the Mac's later edits lose. |
| `deviceId` | Which device made that change (`mac-…`, `ipad-…`, `android-…`). |
| `deletedAt` | `null`, or the UTC time it was deleted. |

## Merge rules

When two versions of a file meet, they are merged **item by item**, never file against file:

| Case | Result |
| --- | --- |
| Item on one side only | Kept |
| Item on both sides | The higher `updatedAt` wins, whole item |
| Delete vs edit | The higher `updatedAt` wins (a delete is an item with `deletedAt`) |
| Keys the app doesn't know (written by a newer version) | Kept, even when an older version's edit wins |
| A journal entry changed on two devices since they last agreed | Both kept: the later one stays the entry, the other becomes a conflict copy, and the entry shows "Merge needed" until you choose |

"Whole item" means a to-do edited on two devices before they sync keeps one edit (the later), not a mix. Mood and gratitude are separate items, so setting your mood on the phone and writing the gratitude line on the Mac keeps both.

## `settings.json`

```json
{
  "format": "journalplan.settings",
  "version": 1,
  "items": {
    "habits": [
      {
        "id": "0193a4c2-…",
        "name": "Read 20 pages",
        "days": ["mon", "tue", "wed", "thu", "fri"],
        "targetCount": 1,
        "goal": null,
        "archived": false,
        "updatedAt": "2026-12-03T10:00:00.000Z-0000-mac-1a2b",
        "deviceId": "mac-1a2b",
        "deletedAt": null
      }
    ]
  }
}
```

`goal` is free text until Phase 5 adds real goals.

## `days/YYYY-MM-DD.json`

```json
{
  "format": "journalplan.day",
  "version": 1,
  "date": "2026-12-03",
  "items": {
    "todos": [
      {
        "id": "0193a4c2-…",
        "text": "Call the vet",
        "done": false,
        "dueDate": "2026-12-04",
        "carriedFrom": "2026-12-02",
        "sortOrder": 0,
        "updatedAt": "…", "deviceId": "…", "deletedAt": null
      }
    ],
    "habitChecks": [
      { "id": "…", "habitId": "0193a4c2-…", "count": 1,
        "updatedAt": "…", "deviceId": "…", "deletedAt": null }
    ],
    "mood": { "value": 4, "updatedAt": "…", "deviceId": "…" },
    "gratitude": { "value": "Ana's soup", "updatedAt": "…", "deviceId": "…" }
  }
}
```

- A to-do lives in the file of the day it is on. When it is carried to another day, it moves to that day's file (`carriedFrom` keeps the day it was first planned for).
- A habit check with `count: 0` is an unchecked habit.
- `mood` is 1–5 or `null` (cleared).

## `weeks/YYYY-Www.json`

```json
{
  "format": "journalplan.week",
  "version": 1,
  "isoWeek": "2026-W49",
  "items": {
    "week": {
      "id": "…",
      "top3": [ { "text": "Ship sync", "goal": "Finish Phase 1" } ],
      "setupDoneAt": "2026-12-06T18:00:00.000Z",
      "reviewAnswers": {},
      "updatedAt": "…", "deviceId": "…", "deletedAt": null
    },
    "weekHabits": [
      { "id": "…", "habitId": "0193a4c2-…", "sortOrder": 0,
        "updatedAt": "…", "deviceId": "…", "deletedAt": null }
    ]
  }
}
```

## `journal/YYYY-MM-DD.md`

```
---
format: journalplan.journal
version: 1
id: "…"
date: "2026-12-03"
updatedAt: "2026-12-03T21:04:11.120Z-0000-mac-1a2b"
deviceId: "mac-1a2b"
audio: []
---
Today I finally …
```

- The body after the second `---` is the entry exactly as typed, and can be edited in any text editor.
- `deletedAt` appears only on a cleared entry (empty body). `conflictOf` appears only on a conflict copy and names the entry it belongs to.
- `audio` lists recordings in `media/audio/` (from M1.7).
- Front matter keys the app doesn't know are kept in place.

**Conflict copies** (`YYYY-MM-DD.conflict-<8 hex>.md`) have the same format, with the version's own stamp and device. Resolving one in the merge view writes the chosen text to the entry and turns the copy into a tombstone (empty body, `deletedAt` set).

## Versions

`version` is the format version the file was written with. A newer version may add keys or new lists under `items`. An older build reads what it knows, merges new lists of items by the same rules, and writes everything else back untouched; it keeps the higher `version` number when it rewrites a file.

## How a sync runs

1. **Pull.** Drive's change log lists files changed since the last pull. Each changed file of ours is downloaded and merged into the local database. The first pull on a device reads the whole folder.
2. **Push.** Each file waiting in the outbox is downloaded again if it changed in Drive, merged, and uploaded. A file is only taken off the outbox once Drive has it and nothing new was queued meanwhile.
3. If two devices upload the same file in the same moment, Drive keeps the last upload. The other device notices on its next pull that some of its edits are missing from Drive, and uploads the file again with everything merged.

The app syncs on launch, on resume, 5 seconds after an edit settles, every 30 seconds while it is open, and when it goes to the background. On Android a background job also syncs about once an hour when the system allows.
