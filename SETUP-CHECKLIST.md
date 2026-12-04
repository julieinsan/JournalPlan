# JournalPlan: Mac setup checklist

Goal: get this Mac ready to build JournalPlan for **macOS, iPad and Android**.
Total time: about 60–90 minutes, mostly waiting for downloads.
When you finish, run step 10 and paste the output to Claude.

Commands go in **Terminal** (press Cmd+Space, type "Terminal", press Return).
Copy each command block exactly as written.

---

## 0. Check the folder is safe to build in (2 min)

This folder is in **Documents**. If iCloud syncs Documents, it can upload thousands of
build files and occasionally corrupt a build.

- [ ] Open **System Settings → [your name] → iCloud → iCloud Drive** (or **Drive**).
- [ ] Look at **Desktop & Documents Folders**.
  - **Off:** you're all set, keep going.
  - **On:** tell Claude. We'll move the project to `~/Developer/JournalPlan` before writing any code.

## 1. Check macOS and free space (2 min)

- [ ] Apple menu → **About This Mac**: note the macOS version (needed later for transcription options).
- [ ] Apple menu → **System Settings → General → Storage**: aim for **at least 40 GB free**
      (approximate; Xcode plus the iPad platform plus the Android tools are large).

## 2. Install Xcode (30–60 min, mostly download)

- [ ] Install **Xcode** from the Mac App Store.
- [ ] Open Xcode once, accept the license, and let it install its extra components.
- [ ] In Terminal:

```bash
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
xcodebuild -downloadPlatform iOS
```

(`sudo` asks for your Mac password; nothing shows as you type. That's normal.)

## 3. Sign in to Xcode with your Apple ID (2 min)

- [ ] Xcode → **Settings → Accounts → +** → **Apple Account**, and sign in.
- [ ] You should see a team named **"Julie Santos (Personal Team)"**. That's the free signing we'll use.

## 4. Install Homebrew (5 min)

Homebrew is the standard Mac installer for developer tools.

- [ ] Check whether you already have it:

```bash
brew --version
```

- [ ] If you see "command not found", install it with the command on https://brew.sh,
      then run the two "Next steps" lines it prints at the end.

## 5. Install CocoaPods (2 min)

Some Flutter plugins still use it for Mac and iPad builds.

```bash
brew install cocoapods
```

## 6. Install Flutter (5–10 min)

```bash
mkdir -p ~/Developer
git clone https://github.com/flutter/flutter.git -b stable ~/Developer/flutter
echo 'export PATH="$HOME/Developer/flutter/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
flutter --version
```

- [ ] `flutter --version` prints a version number.

## 7. Install Android Studio (15–20 min)

```bash
brew install --cask android-studio
```

- [ ] Open **Android Studio** and follow the setup wizard (Standard install).
- [ ] **Settings → Languages & Frameworks → Android SDK → SDK Tools** tab:
      tick **Android SDK Command-line Tools (latest)** → Apply.
- [ ] Back in Terminal, accept the Android licenses (type `y` at each prompt):

```bash
flutter doctor --android-licenses
```

## 8. Prepare the Galaxy S25 (5 min)

- [ ] **Settings → About phone → Software information** → tap **Build number** 7 times
      (enter your PIN if asked). "Developer mode has been turned on."
- [ ] **Settings → Developer options** → turn on **USB debugging**.
- [ ] Connect the phone to the Mac with a USB-C cable and tap **Allow** on the phone.

## 9. Prepare the iPad (5 min)

- [ ] Connect the iPad to the Mac with a cable, unlock it, and tap **Trust**.
- [ ] Xcode → **Window → Devices and Simulators** → select the iPad and wait for it to finish preparing.
- [ ] On the iPad: **Settings → Privacy & Security → Developer Mode** → On (the iPad restarts).
- [ ] Back in Devices and Simulators, tick **Connect via network**, so later installs can happen over Wi-Fi.

## 10. Final check (2 min)

With the phone and iPad both connected:

```bash
flutter doctor -v
flutter devices
```

- [ ] Copy the full output of both commands and paste it to Claude.

`flutter devices` should list **macOS**, the **iPad** and the **Galaxy S25**.
A few warnings in `flutter doctor` are fine (for example about Chrome or VS Code). Claude will tell you which matter.

---

### Optional: an editor for reviewing code

If you like VS Code, install the **Flutter** extension (it adds Dart support too).
That gives you syntax highlighting and one-click "Run" for reviewing what Claude writes.
