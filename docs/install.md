# Installing Submarine

Submarine runs on **macOS 14 (Sonoma) or newer**, on both Apple Silicon and Intel Macs. The app needs no account or subscription, and you can install it without using Terminal.

## Download and install

1. Download the **.dmg** from the [latest GitHub release](https://github.com/YasirKhan36/Submarine/releases/latest).
2. Double-click the file in **Downloads** and drag **Submarine** onto **Applications**.
3. In Finder, choose **Go → Applications** (or press **⇧⌘A**) and double-click **Submarine**. If macOS blocks it, [allow the app in Privacy & Security](#if-macos-blocks-submarine).
4. Click the submarine icon in the menu bar at the top of your screen.

## If macOS blocks Submarine

1. Try opening **Submarine** from **Applications**. On the **Not Opened** alert, click **Done**.
2. Open **System Settings** from the Apple menu (****) in the top-left corner of your screen.
3. Click **Privacy & Security** in the left sidebar and scroll down to the **Security** section.
4. In the message for **Submarine**, click **Open Anyway**.
5. Confirm **Open** and authenticate if prompted. If **Open Anyway** is missing, try opening Submarine again, click **Done**, and return to Privacy & Security.

## Your first minute with Submarine

The first time Submarine opens, a short three-page welcome greets you. You can step through it in a few seconds, skip it from the first page, or open it again any time from **Settings → Show the welcome again**.

<p>
  <img src="images/welcome.png" alt="Submarine welcome screen showing a porthole view of a buoy on the surface and a glowing creature below" width="320">
  &nbsp;&nbsp;
  <img src="images/welcome-menubar.png" alt="Submarine menu bar screen highlighting the periscope icon at the top of the screen" width="320">
</p>

- **Where to find it:** Look for the small submarine icon in the menu bar at the top of your screen. Click it to open your sea, and click away to tuck it back out of sight. You can also search for **Submarine** in **Spotlight** (**⌘Space**) to open the app.
- **Crowded menu bar (MacBooks with a camera notch):** If macOS hides the icon because the top bar is full, the welcome screen notices and walks you through either holding **⌘** while dragging other menu bar icons aside to make room, or opening Submarine from **Spotlight** (**⌘Space**).
- **Two quick choices:** On the last page you can choose whether Submarine should open when you sign in (off by default) and whether to show short tips as you go (on by default). From there, you can also open **Connections** to set up Claude Desktop, Codex, or Claude Code.
- **Floating tips:** As you start using Submarine, up to five short one-time tips drift across the surface as a message in a bottle. Click a bottle to read the hint. The first one shows you how to drop in a task, and the second teaches you to throw that bottle to the birds by dragging it up into the sky. Once you have read a tip, its bottle stays until you move on (open the hatch, dive, open the full window, or close the popup), and then that tip never comes back. You can also throw any bottle away the same way; throwing the first one counts as learning how, so the second tip is skipped. You can turn tips off or replay them from **Settings → Getting started**.

<p>
  <img src="images/tip-bottle.png" alt="Submarine popup showing a message in a bottle floating between two buoys with a closable tip card unrolled above it" width="320">
</p>

## Other ways to install

### Homebrew

```sh
brew tap yasirkhan36/submarine https://github.com/YasirKhan36/Submarine
brew install --cask submarine
```

If macOS blocks the app, follow the [approval steps above](#if-macos-blocks-submarine).

### Build from source

Requires Swift 6 (Xcode 16, or Command Line Tools on macOS 15 or newer via `xcode-select --install`):

```sh
git clone https://github.com/YasirKhan36/Submarine.git
cd Submarine
bash macos/install.sh
```

Building on your own Mac signs the app locally, so macOS will open it straight away without the first-open prompt. Add `--applications` to install to `/Applications` instead of `~/Applications`.

## Updating Submarine

Your tasks and creatures are stored separately from the app, so updating never touches them.

- **Disk image:** Quit Submarine, open the latest `.dmg`, drag the app onto **Applications**, and choose **Replace**.
- **Homebrew:** `brew upgrade --cask submarine`
- **From source:** `git pull && bash macos/install.sh`

## Uninstalling Submarine

### Remove the app (keeps your sea file)

1. Open the full Submarine window (click the submarine icon in the menu bar, then click the expand button in the top-right corner).
2. If you turned on **Open Submarine when you sign in**, turn it off in **Settings**.
3. If you connected Claude Desktop, Codex, or Claude Code, open the **Connections** tab and click **Disconnect** next to each one.
4. Quit Submarine from the top-left menu bar (**Submarine → Quit Submarine**, or press **⌘Q** while the full window is open).
5. Open your **Applications** folder (or `~/Applications` if you built from source) and drag **Submarine** to the Trash.

If you prefer the Terminal:

```sh
brew uninstall --cask submarine      # if installed with Homebrew
bash macos/install.sh --uninstall    # if built from source (add --applications for /Applications)
```

### Also remove your saved sea and settings

Uninstalling the app leaves your sea behind in case you reinstall later. Everything Submarine saves lives in two places:

- Your sea file (and optional MCP launcher): `~/Library/Application Support/Submarine`
- Your preferences: `~/Library/Preferences/local.submarine.plist`

To remove everything cleanly:

- **In Finder:** Press **⇧⌘G**, paste `~/Library/Application Support/Submarine`, press Return, and move the **Submarine** folder to the Trash.
- **With Homebrew:** `brew uninstall --zap --cask submarine`
- **In Terminal:**
  ```sh
  rm -rf "$HOME/Library/Application Support/Submarine"
  defaults delete local.submarine
  ```
