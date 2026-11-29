# Build GuitarQuest on GitHub and install it on your iPhone from Windows

There are four parts: **put the code on GitHub → GitHub builds `GuitarQuest.ipa` on a Mac → download it → install it with Sideloadly.**
You need: a GitHub account, a free Apple ID, your iPhone, and a USB cable.

---

## Part 1: Put the project on GitHub (once)

> Upload **only the `GuitarQuest` folder's contents**: `GuitarQuest/`, `GuitarQuestTests/`, `.github/`, `project.yml`, `.gitignore` and the `.md` files.
> Do **not** upload the parent `Default Project` folder. It contains your other project (CS2 Price Tracker).

**Public or private repository?** Public repos get **unlimited free** macOS build minutes. Private repos on the free plan get 2,000 minutes a month, but macOS minutes count 10×, so that's roughly 200 real minutes, or about 15–20 builds. Both work.

### Option A: GitHub Desktop (recommended, handles the hidden `.github` folder for you)
1. Install **GitHub Desktop** from <https://desktop.github.com> and sign in.
2. **File ▸ Add local repository…** and choose `C:\Users\<you>\Documents\Default Project\GuitarQuest`.
3. It will say "This directory does not appear to be a Git repository". Click **create a repository** and keep the name `GuitarQuest`. Then **Create repository**.
4. Click **Publish repository**. Untick **Keep this code private** if you want unlimited free builds. Then **Publish**.
5. Later changes: edit the files, write a short summary in GitHub Desktop, then **Commit to main** and **Push origin**. Every push starts a new build.

### Option B: Upload in the browser
1. On github.com click **+ ▸ New repository**, name it `GuitarQuest`, and click **Create repository**.
2. Click **uploading an existing file**. In File Explorer, open the `GuitarQuest` folder, select **everything inside it** (Ctrl+A), and drag it onto the page. Click **Commit changes**.
3. Check that `.github/workflows/build.yml` appears in the repository. If it's missing (some browsers skip dot-folders): click **Add file ▸ Create new file**, type `.github/workflows/build.yml` as the name, paste the file's contents, and commit.

---

## Part 2: Let GitHub build the app

1. Open your repository and click the **Actions** tab. If asked, click **I understand my workflows, go ahead and enable them**.
2. A run called **Build unsigned IPA** starts by itself after every push. You can also start one with **Build unsigned IPA ▸ Run workflow**.
3. Wait about 8–15 minutes. A green ✓ means success, a red ✗ means it failed.

### If it failed (likely on the first try, since the code has never been compiled)
1. Click the failed run. Its **Summary** page shows a box titled **❌ Build failed: compiler errors**.
2. Or click the job **Build GuitarQuest.ipa ▸ Show compiler errors** and copy everything between the `=====` lines.
3. Paste that text back to me and I'll fix the code. Then push again (GitHub Desktop: commit + push).
4. The **Unit tests** job runs separately. If it fails, the IPA is still built. Send me its "Show failing tests" output too.

### If it succeeded
1. Open the run's **Summary** page and scroll to **Artifacts**.
2. Click **GuitarQuest-ipa** to download `GuitarQuest-ipa.zip`.
3. Right-click it, choose **Extract All…**, and you get **`GuitarQuest.ipa`**.

---

## Part 3: Prepare Windows (once)

1. Install **iTunes** and **iCloud** from Apple's website, **not** the Microsoft Store versions, which Sideloadly can't use:
   - iTunes: <https://www.apple.com/itunes/> ▸ "Windows" ▸ *Looking for other versions?* ▸ the Windows 64-bit download
   - iCloud: Apple's support page "Download iCloud for Windows" ▸ the direct installer link
   If you already have the Store versions, uninstall them first.
2. Install **Sideloadly** from <https://sideloadly.io> (the official site only).
3. Restart the PC.

---

## Part 4: Install on the iPhone with Sideloadly

1. Connect the iPhone with a USB cable and **unlock it**. Tap **Trust This Computer** and enter your passcode.
2. Open Sideloadly. Your iPhone should appear in the **iDevice** box (if not, open iTunes once, then replug).
3. Drag **`GuitarQuest.ipa`** onto the IPA icon in Sideloadly.
4. Type your **Apple ID** email in the Apple account box and click **Start**.
   - Enter your Apple ID password, and the 2-factor code if asked.
   - Sideloadly signs the app with a free developer certificate tied to that Apple ID. If you'd rather not give a third-party tool your main Apple ID, create a second free Apple ID just for sideloading.
5. Wait for **Done.**
6. **Turn on Developer Mode** (iOS 16 and later). On the iPhone: **Settings ▸ Privacy & Security ▸ Developer Mode ▸ On**. The phone restarts. After it restarts, tap **Turn On** and enter your passcode.
   (The switch only appears after the first sideload attempt.)
7. **Trust your certificate**: go to **Settings ▸ General ▸ VPN & Device Management**, tap your Apple ID under *Developer App*, then **Trust**.
8. Open **GuitarQuest**. When asked, allow the **microphone**, because the tuner and grading need it.

### Things to know
- **The free certificate lasts 7 days.** After that the app won't open until you sideload it again (repeat Part 4 with the same IPA). Your progress and imported songs are kept, as long as you install over the old app and don't delete it first.
- A free Apple ID can have **3 sideloaded apps** installed at once.
- **New version:** push changes, wait for the green build, download the new artifact, and sideload it over the old one.
- **Getting audio and chord files onto the phone:** put MP3/M4A/WAV/`.lrc`/`.txt` files in iCloud Drive (or Files ▸ On My iPhone). In the app, use **Songbook ▸ song ▸ Import** or **+ ▸ Import chord sheet**.
- The app icon is blank for now. That's cosmetic.

### Troubleshooting
| Problem | Fix |
|---|---|
| Sideloadly doesn't see the phone | Unlock the phone, re-tap **Trust**, try another cable/USB port, open iTunes once |
| "Please install iTunes/iCloud (non-Microsoft-Store)" | Part 3, step 1 |
| "Your maximum App ID limit has been reached" | Free accounts allow 10 app IDs per 7 days. Wait, or use the same bundle ID (Sideloadly's default) |
| "Untrusted Developer" when opening the app | Part 4, step 7 |
| "Developer Mode required" | Part 4, step 6 |
| App closes immediately on launch | Tell me what you tapped and what you saw. If you can, send the crash report from **Settings ▸ Privacy & Security ▸ Analytics & Improvements ▸ Analytics Data** (entries starting with `GuitarQuest`) |
| Grading feels late or early | In the player, open ⚙︎ (sliders icon) ▸ Latency calibration. Bluetooth headphones usually need +100…200 ms |
