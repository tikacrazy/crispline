# Changelog

All notable changes to Crispline are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.2] - 2026-12-15

### Fixed
- Settings: when the window is scrolled, rows no longer slide under the close and minimize buttons, and the window opens at the top.

### Changed
- The Settings window shows only the close button; minimize and zoom did nothing useful there.

## [1.1.1] - 2026-12-15

### Changed
- The Settings window scrolls when it is taller than the screen allows, and can be resized.

## [1.1.0] - 2026-12-15

### Added
- Brightness slider for each external display in the menu, and a contrast slider when the display supports it. Uses DDC/CI to change the display's real backlight.
- Software dimming for displays that don't accept DDC/CI commands (often on a Mac's built-in HDMI port).
- Keyboard shortcuts ⌃⌥⌘↑ and ⌃⌥⌘↓ to change the brightness of the display under the pointer, with an on-screen level. Can be turned off in Settings.
- Brightness section in Settings.

## [1.0.0] - 2026-12-14

First public release.

### Added
- HiDPI for external displays on Apple Silicon Macs: pick a "looks like" size from the menu bar, with its text size shown.
- "Keep this resolution?" check that goes back after 15 seconds, like macOS does.
- Choices saved per display and turned back on after plugging in, waking up or logging in.
- Virtual displays removed as soon as their real display is unplugged.
- Settings window with language, launch at login and update options.
- Daily update check against GitHub releases (can be turned off).
- English, Vietnamese, Spanish, French, German, Japanese and Simplified Chinese.

### Changed (compared with the private TikaDisplay builds)
- Renamed to Crispline, with the bundle identifier `io.github.tikacrazy.crispline`.
- English source strings with translations; Settings window, About panel and update check added.

[Unreleased]: https://github.com/tikacrazy/crispline/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/tikacrazy/crispline/releases/tag/v1.0.0
