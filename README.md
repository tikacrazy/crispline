<p align="center"><img src="docs/icon.png" width="128" alt="Crispline icon" /></p>

<h1 align="center">Crispline</h1>
<p align="center"><b>Sharp HiDPI text and brightness control for external displays.</b><br/>A tiny native menu bar app for Apple Silicon Macs, free and open source.</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Download</b></a> ·
  <a href="https://tikacrazy.github.io/crispline/">🌐 Website</a> ·
  <a href="../../issues">🐛 Report a bug</a> ·
  <a href="../../issues">💡 Request a feature</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.1.0-4F46E5?style=flat-square" alt="version 1.1.0" />
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon-native-0EA5E9?style=flat-square" alt="Apple Silicon" />
  <img src="https://img.shields.io/badge/license-MIT-22C55E?style=flat-square" alt="MIT license" />
</p>

<p align="center"><img src="docs/screenshot.png" width="560" alt="Crispline menu: pick a HiDPI size for each external display (illustration)" /></p>

## Why Crispline?

On Apple Silicon Macs, many external displays (1440p, 1600p, ultrawide…) only get a blurry scaled mode, or a HiDPI mode where everything is huge. For example, a 2560×1440 display offers sharp HiDPI only at 1280×720.

Crispline adds the missing sizes. Pick "looks like 1920×1080" on a 2560×1440 display and you get the sharp, Retina-style text rendering at a comfortable size. Paid apps can do this too; Crispline does just this one job, for free.

Macs also can't change the brightness of most external displays, so you reach for the buttons on the display. Crispline adds a brightness slider (and contrast, when the display supports it) to the menu bar, plus keyboard shortcuts.

It is written in plain Objective-C and AppKit and stays in the menu bar.

## ✨ Features

- **HiDPI at any size**: choose from about ten sizes per display, each with its text size (for example "1920 × 1080 HiDPI (text size 133%)").
- **Safe to try**: like macOS, Crispline asks "Keep this resolution?" and goes back after 15 seconds if you don't answer, so a black screen fixes itself.
- **Remembers each display**: your choice is saved per display and turned back on when you plug it in, wake the Mac or log in.
- **Clean unplugging**: when a display is unplugged, its virtual display is removed at once, so no windows get stuck on an invisible screen.
- **Brightness and contrast**: a slider for each external display in the menu. Most displays get their real backlight changed over DDC/CI, like the buttons on the display would.
- **Brightness shortcuts**: ⌃⌥⌘↑ and ⌃⌥⌘↓ change the display under the pointer, with an on-screen level like the Mac's own keys.
- **Works on any display**: when a display doesn't accept brightness commands (often on a Mac's built-in HDMI port), Crispline dims it in software instead.
- **Quit to undo**: quitting Crispline puts every display back to normal.
- **Settings window**, launch at login and a daily **update check** (can be turned off).
- **7 languages**: English, Vietnamese, Spanish, French, German, Japanese and Simplified Chinese. The UI follows your macOS language, or pick one in Settings.

## 📋 Requirements

- A Mac with Apple Silicon (M1 or later)
- macOS 14 Sonoma or later
- An external display. The MacBook's built-in screen is already HiDPI and is left alone.
- No special permissions
- To build from source: Xcode Command Line Tools (`xcode-select --install`)

## 🚀 Installation

### Download (recommended)

1. Download `Crispline-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Crispline.app** to your **Applications** folder.
3. Open it. Crispline is free and not notarized by Apple, so the first time macOS may say it can't verify the developer. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Crispline.app
   ```
   Stuck? The [step-by-step guide](https://github.com/tikacrazy/tikacrazy/blob/main/help/install-mac-apps.md) ([Tiếng Việt](https://github.com/tikacrazy/tikacrazy/blob/main/help/install-mac-apps.vi.md)) explains every message macOS shows, and why it may ask for your password.

On first launch Crispline turns on **Launch at Login** so your displays stay sharp after a restart. You can turn this off in the menu or in Settings.

### Homebrew

```bash
brew tap tikacrazy/tap
brew trust tikacrazy/tap        # newer Homebrew versions ask you to trust third-party taps once
brew install --cask crispline
```

### Build from source

```bash
git clone https://github.com/tikacrazy/crispline.git
cd crispline
make install      # builds a universal app and installs it to /Applications
```

| Command | What it does |
|---|---|
| `make` | Build `build/Crispline.app` |
| `make run` | Build and launch from the build folder |
| `make install` / `make uninstall` | Install to or remove from `/Applications` |
| `make dist` | Build a release zip in `dist/` |
| `make version` | Print the current version |

## 🧭 Usage

1. Click the **display icon** in the menu bar.
2. Under your external display, pick a size. A smaller size makes text bigger; around 133–150% text size feels like a typical Retina setting.
3. Click **Keep** when asked. If the screen goes black or looks wrong, just wait 15 seconds and it goes back.
4. To go back to normal, choose **Off (macOS default)** or quit Crispline.
5. Drag the **brightness** slider under a display, or press **⌃⌥⌘↑** / **⌃⌥⌘↓** with the pointer on it. The shortcuts can be turned off in Settings.

## ⚙️ How it works

macOS only offers HiDPI on an external display at exactly half its resolution. Crispline creates a **virtual HiDPI display** that is twice the size you pick, and makes your real display **mirror** it. macOS draws everything at double resolution and scales it down to your display's real resolution, so text and lines come out much sharper than in the usual scaled modes.

The virtual display uses CoreGraphics' private `CGVirtualDisplay` API, the same approach other display utilities such as BetterDisplay and DeskPad use. The color values for the virtual display follow the sRGB values used by Chromium.

Brightness and contrast use **DDC/CI**, the standard most displays accept over their video cable. On Apple Silicon, Crispline sends the messages through IOKit's private `IOAVService` I2C functions, the approach used by MonitorControl and m1ddc. Displays that don't answer are dimmed by lowering their color levels (gamma), which macOS resets when Crispline quits.

## 🧩 Compatibility and limits

| macOS | Status |
|---|---|
| 14 Sonoma, 15 Sequoia | ✅ Supported |
| 26 Tahoe | ✅ Tested on 26.2 |
| Newer versions | ⚠️ Not tested yet |

> **Please note:** `CGVirtualDisplay` is a private Apple API. Apple doesn't document it and could change it in any macOS update. If that happens, Crispline may stop working (choosing a size shows an error and your display stays as it is) until it is updated. If you try Crispline on a newer macOS, please [open an issue](../../issues) to say whether it works.

Other things to know:

- Because the real display mirrors the virtual one, it shows up as **mirrored** in System Settings → Displays. That is expected.
- The refresh rate is copied from the display's current mode. HDR and variable refresh rate are not passed through.
- Drawing at double resolution uses a little more GPU memory, which is not a problem on Apple Silicon.
- Brightness over DDC/CI depends on the display and the cable. It often works over USB-C, DisplayPort and Thunderbolt, and often not through the HDMI port of an M1/M2 Mac mini or some adapters and docks. Those displays are dimmed in software, which can't go brighter than the display's own setting.
- Intel Macs can already use HiDPI on many displays and are not supported or tested.

## 🗑 Uninstall

1. Choose **Quit Crispline** from the menu (your displays go back to normal), then delete `/Applications/Crispline.app`.
2. If it still shows under **System Settings → General → Login Items**, remove it there.

## 🔒 Privacy

Crispline runs entirely on your Mac, collects no data and needs no permissions (the brightness shortcuts use the standard hotkey API, not Accessibility access). Its only network request is the update check: once a day it asks `api.github.com` for the latest Crispline release, without sending anything about you or your Mac. You can turn it off in Settings.

## 🛠 Project structure

```
src/                  Objective-C sources
  AppDelegate.m       Menu, saving choices per display, the "Keep this resolution?" check
  HiDPIManager.m      Creates the virtual HiDPI display and the mirror
  DisplayBrightness.m Brightness and contrast over DDC/CI, or software dimming
  BrightnessUI.m      Menu sliders and the on-screen brightness level
  HotkeyManager.m     Brightness keyboard shortcuts
  SettingsWindowController.m  The Settings window
  UpdateChecker.m     Daily check for a new GitHub release
Resources/            App icon and localizations
scripts/              Icon rendering and release scripts
build.sh, Makefile    Build without Xcode
```

## 🤝 Contributing

Issues and pull requests are welcome, especially reports of which displays and macOS versions work. The non-English translations other than Vietnamese were machine-assisted, so corrections from native speakers are very welcome.

To release a new version, add a section to `CHANGELOG.md` and run `scripts/release.sh 1.2.0 --publish`. It builds the app on your Mac, then pushes and creates the GitHub release (with the [GitHub CLI](https://cli.github.com)).

## 🧠 How it was built

Crispline was designed and tested by me, with an AI assistant (Claude) writing much of the code.

Sister apps: [Taskline](https://github.com/tikacrazy/taskline), a Windows-style taskbar, and [Menuline](https://github.com/tikacrazy/menuline), which hides the menu bar icons you don't need.

## ⭐ Support

Crispline is free. If it makes your display nicer to look at, give the repo a ⭐, report bugs or share it with a friend. It really helps.

## 📄 License

[MIT](LICENSE) © 2026 Tika Crazy

<sub>Apple, Mac, macOS and Retina are trademarks of Apple Inc. Crispline is an independent project and is not affiliated with or endorsed by Apple.</sub>
