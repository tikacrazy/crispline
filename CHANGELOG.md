# Changelog

All notable changes to Crispline are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
