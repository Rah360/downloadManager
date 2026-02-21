# Downloads Organizer CLI

Organizes files in your Downloads folder by type.
It works strictly on `~/Downloads`.

## What it does
- Moves `*.pdf` into `PDFs/`
- Moves images into `Images/`
- Moves videos into `Videos/`
- Moves audio into `Audio/`
- Moves archives into `Archives/`
- Moves docs/spreadsheets/presentations/code/installers to matching folders
- Moves top-level folders into `Folders/`
- Unrecognized file types go to `Others/`
- Handles duplicate names safely (`file (1).ext`, `file (2).ext`, ...)

## Usage

One-time organize:

```bash
python3 organize_downloads.py
```

Preview only (no moves):

```bash
python3 organize_downloads.py --dry-run
```

Watch continuously for new files:

```bash
python3 organize_downloads.py --watch
```

`--watch` first organizes all current uncategorized files in the folder, then keeps organizing new files as they arrive.

## Run on every login (macOS launchd)

1. Create plist file:

```bash
mkdir -p ~/Library/LaunchAgents
cat > ~/Library/LaunchAgents/com.user.downloads.organizer.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>com.user.downloads.organizer</string>

    <key>ProgramArguments</key>
    <array>
      <string>/usr/bin/python3</string>
      <string>/Users/rahulsawant/Documents/ai/codex/organize_downloads.py</string>
      <string>--watch</string>
      <string>--interval</string>
      <string>5</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>StandardOutPath</key>
    <string>/tmp/downloads-organizer.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/downloads-organizer.err</string>
  </dict>
</plist>
PLIST
```

2. Load it:

```bash
launchctl load ~/Library/LaunchAgents/com.user.downloads.organizer.plist
```

3. If updated later:

```bash
launchctl unload ~/Library/LaunchAgents/com.user.downloads.organizer.plist
launchctl load ~/Library/LaunchAgents/com.user.downloads.organizer.plist
```

4. To stop:

```bash
launchctl unload ~/Library/LaunchAgents/com.user.downloads.organizer.plist
```

## macOS App (GUI)

A native macOS app is available at:

- `/Users/rahulsawant/Documents/ai/codex/macos-app`

Build the app bundle:

```bash
/Users/rahulsawant/Documents/ai/codex/macos-app/build_app.sh
```

Open the app:

```bash
open "/Users/rahulsawant/Documents/ai/codex/macos-app/build/Downloads Organizer.app"
```

In the app window:
- `Run Once` organizes current files in `~/Downloads`.
- `Start` runs continuous watch mode.
- `Stop` stops watch mode.
