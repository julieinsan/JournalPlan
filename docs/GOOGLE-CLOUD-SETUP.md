# JournalPlan: Google Cloud setup

Goal: a free Google Cloud project that lets JournalPlan read and write **only its own files**
in your Drive (`drive.file` scope), with sign-in that doesn't expire every 7 days.
Total time: about 25 minutes. Nothing here costs money, and no billing account is needed.

Use the **personal Google account whose Drive will hold your journal** for every step.
If Google's wording differs slightly from this guide, tell Claude what you see.

**Credentials rule:** client IDs and the secret go into `config/google_oauth.json`
(git-ignored). Never paste them into chat. The checker in Part F confirms them without showing them.

App identifiers used below (the same for Android, iPad and Mac):

| Thing | Value |
| --- | --- |
| Package name / Bundle ID | `com.juliesantos.journalplan` |
| Android debug SHA-1 | `9B:17:F8:F9:3E:8D:26:16:52:D8:4A:4F:2D:6C:EF:DA:58:E7:50:40` |

(The SHA-1 is a public fingerprint of your Mac's debug signing key, not a secret.
To print it again: `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android | grep SHA1`
using the `keytool` inside Android Studio: `"/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"`.)

---

## Part A. Create the project (3 min)

- [ ] Open https://console.cloud.google.com and check the avatar (top right) is your personal account.
- [ ] If asked, accept the Terms of Service. Decline the email updates.
- [ ] Click the **project picker** (top left, next to "Google Cloud") → **New project**.
  - Project name: `JournalPlan`
  - Project ID: keep what Google suggests (for example `journalplan-123456`). It can't be changed later, and it's never shown to you at sign-in.
  - Location / Organization: **No organization**
  - Click **Create**.
- [ ] When the bell notification says it's ready, click **Select project**. The picker now shows **JournalPlan**.

## Part B. Enable the Google Drive API (1 min)

- [ ] ☰ menu → **APIs & Services → Library**.
- [ ] Search `Google Drive API`. Pick the one by Google Enterprise API named exactly **Google Drive API**
      (not "Drive Activity API", "Drive Labels API" or "Google Picker API").
- [ ] Click **Enable**. You land on its overview page showing "API enabled".

## Part C. Google Auth Platform: branding and audience (5 min)

What used to be the "OAuth consent screen" is now called **Google Auth Platform**.

- [ ] ☰ menu → **APIs & Services → OAuth consent screen** (it opens Google Auth Platform) → **Get started**.
  1. **App information:** App name `JournalPlan`; User support email: your Gmail → **Next**.
  2. **Audience:** **External** → **Next**. ("Internal" is for Workspace accounts and is greyed out for you.)
  3. **Contact information:** your Gmail → **Next**.
  4. **Finish:** tick "I agree to the Google API Services: User Data Policy" → **Continue** → **Create**.
- [ ] Left sidebar → **Branding**. Check:
  - App name `JournalPlan`, user support email and developer contact email are filled in.
  - **App logo: leave empty.** Uploading a logo triggers Google's brand verification, which takes days and isn't needed.
  - App domain (home page, privacy policy) and Authorized domains: leave empty for now.
    Publishing needs them, so Part G0 fills them in with your GitHub Pages site.
  - Click **Save** if you changed anything.

## Part D. Data access: the one scope (2 min)

- [ ] Left sidebar → **Data Access** → **Add or remove scopes**.
- [ ] In the filter box type `drive.file`. Tick the row **`.../auth/drive.file`**
      (API: Google Drive API; "See, edit, create, and delete only the specific Google Drive files you use with this app").
      Don't tick `.../auth/drive` or `.../auth/drive.readonly`: those see all of your Drive and are "restricted".
- [ ] Click **Update**. The scope appears under **Your non-sensitive scopes**. If it shows under sensitive or restricted, it's the wrong one: remove it and try again.
- [ ] Click **Save**.

(Sign-in libraries also ask for your basic profile and email so the app can show which account is signed in. Those are non-sensitive too, and don't need adding here.)

### ✋ Checkpoint 1: tell Claude "Parts A–D done" (or what went differently).

---

## Part E. Create the four OAuth clients (10 min)

First make the credentials file and open it:

```bash
cd ~/Documents/JournalPlan
cp config/google_oauth.example.json config/google_oauth.json
open -a TextEdit config/google_oauth.json
```

In TextEdit, only **paste between the existing quotes**. Don't type quote marks yourself:
TextEdit may turn them into curly quotes and break the file. Save with Cmd+S after each client.

For each client: left sidebar → **Clients** → **+ Create client**.

### E1. Android (phone)

- [ ] Application type **Android**
  - Name: `JournalPlan Android (debug)`
  - Package name: `com.juliesantos.journalplan`
  - SHA-1 certificate fingerprint: `9B:17:F8:F9:3E:8D:26:16:52:D8:4A:4F:2D:6C:EF:DA:58:E7:50:40`
  - Leave "Custom URI scheme" off.
- [ ] **Create**. Copy the **Client ID** into `android_client_id`.

(Later, when we make the sideloaded release APK with its own signing key, we add a second Android client with the release SHA-1. That's one more minute then.)

### E2. iOS (iPad)

- [ ] Application type **iOS**
  - Name: `JournalPlan iPad`
  - Bundle ID: `com.juliesantos.journalplan`
  - App Store ID and Team ID: leave empty.
- [ ] **Create**. Copy the **Client ID** into `ios_client_id`.
- [ ] Open the client you just made (click its name in the Clients list). Copy the **iOS URL scheme**
      (starts with `com.googleusercontent.apps.`) into `ios_url_scheme`.
      You don't need to download the plist.

### E3. Desktop (Mac)

- [ ] Application type **Desktop app**
  - Name: `JournalPlan Mac`
- [ ] **Create**. The dialog shows the Client ID and Client secret **once**: Google won't show the secret again.
  - Copy the **Client ID** into `desktop_client_id`.
  - Copy the **Client secret** (starts `GOCSPX-`) into `desktop_client_secret`.
  - Optional backup: click **Download JSON** and store it in your password manager, then delete it from Downloads.
    Don't put it in the repo: it's a different format from `google_oauth.json`.

(For a desktop app Google treats this "secret" as not truly secret: it ships inside the app. We still keep it out of git out of good habit.)

### E4. Web (needed by Android sign-in, no server involved)

Android's sign-in system (Credential Manager) requires a "server client ID", and that must be a **Web application** client,
even though JournalPlan has no server. The app only uses its ID.

- [ ] Application type **Web application**
  - Name: `JournalPlan Android sign-in (server ID)`
  - Authorized JavaScript origins and redirect URIs: **leave empty**.
- [ ] **Create**. Copy the **Client ID** into `web_client_id`. Ignore its secret; we never use it.

## Part F. Check the credentials file (1 min)

```bash
cd ~/Documents/JournalPlan
./scripts/check-oauth-config.sh
```

- [ ] It ends with **All good.** It prints only ✓/✗ lines, never the values, so you can paste its output to Claude.

## Part G0. Homepage and privacy policy on GitHub Pages (10 min)

Google won't publish an External app without a public **homepage** and **privacy policy** URL.
They're two static pages in `site/` (plus a stylesheet). No app data goes there.
They're public, so they mention no name or email.

1. **GitHub account.** Sign in at https://github.com, or create a free account.
   Your username becomes part of the URL (`<username>.github.io`).
2. **New repository:** **+** (top right) → **New repository**.
   - Repository name: `journalplan-site`
   - **Public** (free GitHub Pages needs a public repo; JournalPlan's code will live in a separate private one)
   - Leave "Add a README" unticked → **Create repository**.
3. **Upload the pages:** on the empty repo page click **uploading an existing file**.
   In Finder open `~/Documents/JournalPlan/site` and drag in **index.html, privacy.html and style.css**
   (the files, not the folder) → **Commit changes**.
4. **Turn on Pages:** repo **Settings** → **Pages** (left sidebar) →
   Source **Deploy from a branch** → Branch **main**, folder **/ (root)** → **Save**.
   After 1–2 minutes the page shows "Your site is live at `https://<username>.github.io/journalplan-site/`".
5. Open both pages in a browser and check they load:
   - `https://<username>.github.io/journalplan-site/`
   - `https://<username>.github.io/journalplan-site/privacy.html`
6. **Google Auth Platform → Branding:**
   - Application home page: `https://<username>.github.io/journalplan-site/`
   - Application privacy policy link: `https://<username>.github.io/journalplan-site/privacy.html`
   - Terms of service: leave empty.
   - Authorized domains → **Add domain**: `<username>.github.io`
     (the whole thing, not just `github.io`; Google treats each GitHub user's site as its own domain).
   - **Save.** If Google says the domain must be verified, stop and tell Claude: that's a 5-minute Search Console step we can add.

## Part G. Publish to "In production" (2 min)

This removes Google's 7-day sign-in expiry that applies in Testing status.

- [ ] Left sidebar → **Audience**. Publishing status: **Testing** → click **Publish app** → **Confirm**.
- [ ] Status now reads **In production**. Because you only use a non-sensitive scope and no logo,
      Google shouldn't ask for verification. If it offers to **Prepare for verification**, don't. Tell Claude instead.
- [ ] User type stays **External**. You don't need test users any more.

What to expect later: at the first sign-in on each device Google shows
**"Google hasn't verified this app."** Click **Advanced → Go to JournalPlan (unsafe)** → **Continue**.
That's normal for a personal app, and you do it once per device.

### ✋ Checkpoint 2: tell Claude "Parts E–G done" and paste the output of the checker.
