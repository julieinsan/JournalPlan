# JournalPlan product spec

Dec 2, 2026 · Julie Santos
Live version (with comments and the roadmap diagram): https://claude.ai/artifact/3mvgVfqXa7VAoNojhqxYXn
This file is a snapshot. If the two differ, the live version wins.

## Overview

JournalPlan is a personal planner, journal and habit app for macOS, iPad and Android, styled after the Clever Fox Weekly Planner. All data lives in my own Google Drive, with no third-party server. Its job is to make a daily practice of planning, reflecting and creating stick.

**Goals**

- One home for goals, weekly plans, daily to-dos, habits and journal entries.
- A daily habit that survives busy weeks: a 1-minute minimum day, forgiving streaks, timely nudges.
- A daily creative practice through a themed prompt and the tools to complete it in the app.
- High-quality voice capture, so speaking is as good as typing.
- Data I own and can read without the app: plain Markdown and JSON in Drive.

**Non-goals for v1**

- Sharing, multiple users or social features.
- iPhone, Windows or a web version.
- AI coaching or auto-generated journal content. Voice is transcribed, not rewritten.
- Syncing with Google Calendar. This is a candidate for later.

**Constraints**

- **User:** one person (me), on a Mac, a Galaxy S25 phone and a 10th-generation iPad.
- **Account:** a personal Google account, not Workspace.
- **Hosting:** none. The apps install locally and talk only to Google APIs.
- **Build:** Claude writes most of the code, and I review and run it.

## Platforms and architecture

The app is one Flutter codebase built as native macOS, iPad and Android apps. It is local-first: every read and write goes to an on-device database, and a sync engine mirrors changes to a `JournalPlan/` folder in Google Drive.

| Layer | Choice | Why |
| --- | --- | --- |
| UI and app logic | Flutter (Dart), Riverpod for state | One codebase for macOS, iPad and Android, native builds |
| Local store | SQLite through Drift | Instant, offline-first, reliable queries |
| Sync | Custom engine over Drive API v3 | No server; Drive is the only backend |
| Auth | Google Sign-In on Android and iPad, loopback OAuth on macOS | Standard for installed apps, no hosted redirect |
| Speech | whisper.cpp on the Mac; built-in recognizers on phone and iPad (see Voice) | Offline, private, high accuracy |
| Notifications | Local notifications on all three devices | No push server needed |
| Distribution | Signed APK sideloaded; Mac and iPad apps built locally with free Apple ID signing | No app store required |

**Sync rules**

- Every record has an ID, an `updatedAt` time and a device ID. Changes go into a local outbox and upload when online.
- Each day is its own file, so devices rarely touch the same file.
- On a conflict, the newer edit wins per item, not per file. A journal entry edited on two devices keeps both versions and flags it for me to merge.
- Sync runs on launch, on resume, after an edit settles for 5 seconds, and every 15 minutes while open.

**Google sign-in setup for a personal account**

- Create a free Google Cloud project, enable the Drive API, and make OAuth clients for Android, iOS (iPad) and desktop. This is a credential, not hosting.
- Request only the `drive.file` scope, so the app sees only the files it creates. Google classes it as non-sensitive.
- While the app is in **Testing** status, Google expires a test user's sign-in seven days after consent. Moving it to **In production** removes that limit. Publishing with only `drive.file` needs the Branding page filled in, but not the full review that sensitive scopes require.
- Google will show an "unverified app" warning at first sign-in. That's expected for a personal app, and I click through it once per device.

**iPad weekly reinstall (free signing)**

Free signing stops the iPad app from opening 7 days after each install. Data on the iPad and in Drive is kept; reinstalling over the expired copy restores it.

- **Automatic:** a scheduled job on the Mac rebuilds and installs the app on the iPad over Wi-Fi every 5 days, in the evening. It needs the Mac awake and the iPad on the same network.
- **Countdown:** the iPad app reads its own expiry date and shows a quiet banner 2 days before it lapses.
- **Fallback:** if the automatic install fails, the Mac shows a notification with a one-click "Reinstall to iPad" action that runs the same script.
- **One-time setup:** sign in to Xcode with my Apple ID, turn on Developer Mode on the iPad, and pair it with the Mac once by cable.

## Data model and Drive layout

Drive holds human-readable files; the local database is a fast index built from them. If the app disappeared, every entry would still be readable in Drive.

```
JournalPlan/
  settings.json            habits library, reminder times, theme
  goals.json               yearly goals and quarterly milestones
  prompts.json             creative prompt deck (editable)
  2026/
    months/2026-12.json    monthly focus, reflection
    weeks/2026-W49.json    weekly habits, top 3, review
    days/2026-12-02.json   to-dos, habit checks, mood, prompt status
    journal/2026-12-02.md  journal entry in Markdown
  media/
    audio/2026-12-02-0814.m4a
    sketches/2026-12-02.png
    photos/
```

| Entity | Key fields | Stored in |
| --- | --- | --- |
| Goal | id, title, why, year, quarter milestones, status | `goals.json` |
| Week | ISO week, top 3 (each linked to a goal), habits for the week, review answers | `weeks/` |
| Habit | id, name, days of week, target count, linked goal | `settings.json` library + `weeks/` |
| Day | date, to-dos, habit checks, mood (1–5), gratitude, prompt id and status | `days/` |
| To-do | id, text, done, due date, carried-over flag | inside its Day |
| Journal entry | date, Markdown body, linked audio clips | `journal/` |
| Prompt | id, weekday theme, text, type (write, sketch, photo, code) | `prompts.json` |
| Creative piece | date, prompt id, text, image or code | `days/` + `media/` |

To-dos left unfinished carry over to the next day with a flag, so nothing silently disappears.

## Features

The app follows the Clever Fox rhythm: set the vision once a year, plan each month and week, then live each day.

**Vision and goals**

- Up to 5 yearly goals, each with a "why" line and quarterly milestones.
- Every weekly priority and habit can link to a goal, so the goal page shows real progress.

**Monthly page**

- Calendar grid with to-do counts and a mood colour per day.
- 3 focus areas for the month and a 5-question end-of-month reflection.

**Weekly setup (guided, about 5 minutes)**

1. Review last week's habit grid and carried-over to-dos.
2. Choose this week's habits from the library (suggested limit: 5).
3. Set the top 3 priorities and link each to a goal.
4. Preview the week's creative themes and optionally swap any.

**Daily page**

- To-dos: add, check off, reorder, set a due date, carry over.
- Habits: one-tap checks for today; the week grid fills as you go.
- Creative prompt card for the weekday theme (see Creative practice).
- Journal: a rotating guiding question, free writing, and voice clips.
- Mood (1–5) and one gratitude line.

**Calendar of to-dos**

- Month and week views of to-dos by date; drag a to-do to another day.

**Weekly review**

- Auto-filled stats: habit completion %, to-dos done, prompts completed, journal days.
- Four prompts: wins, what got in the way, what I learned, what carries over.

**Search and history**

- Full-text search across journal entries and creative pieces.
- "On this day" shows entries from a month and a year ago.

## Engagement design

The app rewards showing up, not perfection: a 1-minute minimum day keeps the streak, and one missed day never resets it.

- **Minimum viable day.** One journal line, one habit check, or one voice clip counts as "showed up."
- **Forgiving streaks.** Follows the "never miss twice" rule: a single missed day is shown but doesn't break the streak; two in a row does. Two free skip days a month cover travel or illness.
- **Smart nudges.** A morning plan reminder and an evening reflection reminder at times I set. Each is skipped if I've already done it. The Sunday reminder opens weekly setup.
- **Quick capture.** A macOS menu bar item and global hotkey for a voice note or to-do; Android and iPad home-screen widgets for today's habits and prompt, plus a quick-settings tile to start recording.
- **Visible progress.** The weekly habit grid, a year-in-pixels mood map, and the creative gallery. No points, badges or leaderboards.
- **One small delight a day.** A checkbox that fills like ink, a soft chime when the week's grid completes. Never confetti or pop-ups that block the screen.
- **Gentle re-entry.** After 3 or more days away, the app opens to a short "welcome back" screen with no backlog of missed items.

## Voice and transcription

Transcription runs fully on-device in two passes: a fast live preview while I speak, then a high-accuracy final pass with Whisper large-v3-turbo on the Mac. Audio never leaves my devices except as my own files in Drive.

**Voice modes**

- **Quick capture:** hold to talk; the text lands as a journal line or a to-do. Ships in the MVP (Phase 1).
- **Morning brain-dump:** speak freely; each sentence becomes a suggested to-do that I confirm or discard.
- **Evening reflection:** 2–3 spoken questions; the answers become the day's journal entry, with the audio linked.

**Engines**

| Stage | macOS | Android (Galaxy S25) | iPad (10th gen) |
| --- | --- | --- | --- |
| Live preview | Apple SpeechAnalyzer (macOS 26+) or a small Whisper model | Android's built-in speech recognizer | Apple's built-in recognizer: newest API if the device supports it, else dictation |
| First transcript | Whisper large-v3-turbo via whisper.cpp, Metal-accelerated | Built-in recognizer's final text | Built-in recognizer's final text |
| Upgrade pass | Re-transcribes phone and iPad clips with large-v3-turbo on next sync | — | — |

The upgrade pass makes the no-model design work: the phone and iPad store no voice models, and the Mac quietly replaces their transcripts with better ones, usually the same day. Until then an entry shows a small "draft transcript" marker. The upgrade never overwrites a transcript I've edited.

**Quality levers**

1. **Clean capture:** 16 kHz mono, with the system's noise suppression on and a level meter so I can see I'm being heard.
2. **Voice activity detection (Silero VAD):** trims silence before transcribing, which also stops Whisper inventing text in long pauses.
3. **Personal vocabulary:** a list of names and terms (people, OKR, VHA, project names) passed to Whisper as its starting prompt so they're spelled right.
4. **Learning from corrections:** when I fix a misheard word, the app offers to add it to the vocabulary.
5. **Keep the audio:** every clip is saved as .m4a in Drive, so any entry can be re-transcribed when models improve.
6. **Readable output:** paragraphs break at long pauses; filler words ("um", "uh") are removed, with a setting to keep them.

**Measuring quality**

- A built-in test bench: I record 10 reference clips once and type their true text. Each engine and model is scored by word error rate (WER), the share of words it gets wrong.
- Target for the final pass: WER under 5% on my own clips. Model choice is decided by this score, not by guesswork.

Models download once on first setup from their public source, then run offline. They are not stored in Drive, and only the Mac keeps them: the phone and iPad store no voice models.

## Creative practice

Each day has one creative prompt from that weekday's theme, sized for 10–15 minutes and completed inside the app.

| Day | Theme | Example prompt | Tool |
| --- | --- | --- | --- |
| Mon | Micro-fiction | A story in 100 words that starts with a door left open | Writing + timer |
| Tue | Sketch | Draw the view from where you're sitting, in 10 minutes | Sketch canvas |
| Wed | Six-word memoir | Describe this week in exactly six words | Writing |
| Thu | Photo | Find something red and photograph it from an odd angle | Camera or photo picker |
| Fri | Constraint poem | A poem without the letter E | Writing |
| Sat | Doodle or creative code | Draw a pattern with 20 lines of code | Sketch canvas or code pad |
| Sun | Letter to future self | What do you want to remember about this month? | Writing |

- **Prompt deck:** ships with about 30 prompts per theme in `prompts.json`; I can add, edit or retire prompts.
- **No repeats:** a prompt doesn't come back for 90 days.
- **Re-roll:** one re-roll a day for a different prompt in the same theme.
- **Code pad:** a small sandbox that draws shapes from simple code, previewed live.
- **Gallery:** every finished piece, filterable by theme and month, with a "this time last year" view.
- **Optional habit:** completing the prompt can count as a weekly habit.

## Design system and main screen

The look is warm paper, calm type and two accent colours with fixed meanings. Playfulness comes from motion and small details, never from clutter.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| Paper | #FAF8F3 | #1C1B19 | App background |
| Card | #FFFFFF | #262522 | Cards and panels |
| Ink | #2C2C2A | #EDEBE4 | Body text |
| Teal | #1D9E75 | #5DCAA5 | Habits, progress, "done" |
| Coral | #D85A30 | #F0997B | Creative prompt, voice |

- **Type:** a serif (such as Source Serif) for journal text and dates; a clean sans (such as Inter) for interface labels.
- **Shape:** 12 px card corners, hairline borders, no drop shadows.
- **Motion:** 150–250 ms ease-out; checkboxes fill like ink; respects the system's reduce-motion setting.
- **Accessibility:** text contrast at least 4.5:1, tap targets at least 44 px, and full keyboard navigation on Mac.

**Main screen (macOS)**

A week strip runs across the top with today highlighted. Below it, two columns: the top 3 priorities and today's to-dos on the left; the weekly habit grid and the coral prompt card on the right. The journal spans the bottom, with a "Talk it out" button in the header for voice. On iPad, landscape uses the same two-column layout and portrait stacks it, with Apple Pencil in the sketch canvas. On Android the blocks stack in one column, with the prompt and habits first.

## Build phases

The build runs in five phases, and each one ships to my own devices only after its gate is met in real daily use.

| Phase | Scope | Gate |
| --- | --- | --- |
| 1 · MVP | Daily page, to-dos, habits, journal, weekly setup; Drive sync, sign-in, voice capture; Mac, iPad and Android builds; iPad auto-reinstall | Edits sync both ways in 1 min; no lost edits over 2 weeks |
| 2 · Habit loop | Reminders, forgiving streaks, weekly review, mood; Android widget, Mac menu bar quick capture | Showed up 5 of 7 days for 2 straight weeks |
| 3 · Creative layer | Prompt deck, weekday themes, re-roll; sketch canvas, code pad, photo prompts, gallery | 4 prompts done a week for 2 straight weeks |
| 4 · Voice quality | Live preview, VAD, personal vocabulary, upgrade pass; brain-dump to to-dos, evening reflection, test bench | Final-pass WER under 5% on 10 reference clips |
| 5 · Long view | Yearly goals, monthly page, year-in-pixels mood map; goal-linked habits, search, on this day | 8-week success metrics met, then plan what comes next |

Claude writes each phase as a reviewable set of changes with tests; I review, run it on my devices, and use it before the next phase starts. Basic voice capture ships in the MVP. The work that raises transcription quality comes fourth so the app's daily habit is proven before the heaviest engineering.

## Risks, decisions and success metrics

The biggest risks are sync conflicts and transcript quality on the phone and iPad; both have a fallback built into the design.

| Risk | Fallback |
| --- | --- |
| Sync conflict loses an edit | Per-item merge; journal conflicts keep both versions; Drive keeps file revisions |
| Phone and iPad transcripts are less accurate | Mac upgrade pass replaces them; marked as drafts until then |
| Google sign-in expires every 7 days | Publish the OAuth app to In production in Phase 1 |
| Android kills background sync | Sync on open and resume; WorkManager for a periodic job |
| macOS blocks an unsigned app | Build locally and sign with a free Apple ID (Personal Team); no paid account needed |

**Decisions (Dec 2, 2026)**

- **Mac signing:** no paid Apple Developer account. The app is built on my Mac and signed with a free Apple ID (Personal Team) certificate, so macOS keeps the microphone and Keychain permissions between builds.
- **Android:** Samsung Galaxy S25, with no voice models on the phone. Live text comes from Android's built-in recognizer; the Mac produces the final transcript. Local storage is the app plus the last 30 days of audio; Drive keeps all audio.
- **iPad:** iPad (10th generation, A14 chip, iPadOS 26.5), built alongside the Mac and Android apps from Phase 1. Free Apple ID signing with an automated weekly reinstall. Revisit the $99/year developer account once the app is stable.
- **Encryption:** nice to have, not in v1. Backlog: optional passphrase encryption for journal files in Drive.

**Success metrics (first 8 weeks)**

- Showed up on at least 5 of 7 days each week.
- Weekly setup completed on at least 6 of 8 Sundays.
- At least 4 creative prompts completed per week.
- Final-pass transcription WER under 5% on my test clips.
