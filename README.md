<p align="center"><img src="docs/images/logo.svg" width="128" alt="Boothtag logo"></p>

# Boothtag

A macOS menu bar app that gives each of your Spaces (desktops) a name, a color and an icon, and lets you jump to any of them by typing.

Think of each Space as a booth, and Boothtag as the name tag on it.

![Quick Switcher](docs/images/quick-switcher.png)

## Features

- **Names, colors and icons for each Space**, kept across restarts. An icon can be an SF Symbol or an emoji.
- **Menu bar** shows the current Space's badge and name. Its menu lists every Space, grouped by display.
- **Quick Switcher** (default ⌃⌥Space):
  - Type to filter, then press ↩ to jump.
  - Press 1–9 on an empty field to jump to that desktop number.
  - ⌘↩ edits the selected Space; esc closes the switcher.
- **Jump back** to the previous Space (default ⌃⌥Tab).
- **Per-Space shortcuts**, set in Settings › Spaces.
- **Space names in Mission Control**, on the Spaces bar.
- **Setup guide** that checks the macOS settings the app depends on.
- English and Traditional Chinese (follows the system language).

![Menu bar](docs/images/menu-bar.png)

![Settings › Spaces](docs/images/settings-spaces.png)

## Requirements

- macOS 14 or later
- Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) to build

There is no prebuilt download yet: build it from source.

## Build

```sh
xcodegen generate
xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Boothtag.app
```

Run the tests with:

```sh
xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -derivedDataPath build/DerivedData test
```

The `.xcodeproj` is generated, so it is not in git. Change `project.yml` instead.

### Signing

Out of the box the app is signed ad hoc, which needs no Apple account. macOS then treats every rebuild as a new app, so you have to turn on its Accessibility permission again after each build.

To keep the permission across rebuilds, sign with your own team:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
# then set DEVELOPMENT_TEAM in Config/Local.xcconfig
```

A free Apple ID's Personal Team works. `Config/Local.xcconfig` is ignored by git. Moving the app to a new path asks for the permission again.

## macOS settings it needs

| Setting | Why |
|---|---|
| Privacy & Security › Accessibility › Boothtag on | The app changes Spaces by sending Mission Control's keyboard shortcuts. |
| Desktop & Dock › "Automatically rearrange Spaces based on most recent use" off | Keeps Spaces in a fixed order, so names stay on the right Space. |
| Keyboard › Keyboard Shortcuts › Mission Control › "Switch to Desktop N" on (recommended) | Jumps directly, on any display. Without these, the app steps one Space at a time with ⌃←/⌃→, and only on the focused display. |

The setup guide, opened from the menu bar, checks these for you.

## How it works

- `CGSCopyManagedDisplaySpaces` and `CGSGetActiveSpace` list displays and Spaces. Settings are keyed by each Space's uuid.
- Switching sends the user's own Mission Control shortcuts, read from `com.apple.symbolichotkeys`, with `CGEventPost`.

The two `CGS` functions are private macOS APIs. Boothtag only reads from them, and System Integrity Protection stays on. Because they are private, a macOS update can break them, and the app cannot be sandboxed or sold on the Mac App Store.

## Privacy

Boothtag makes no network connections. Your names, colors and icons are stored in `~/Library/Application Support/Boothtag/spaces.json`. Shortcuts and preferences are stored in the app's UserDefaults.

## Acknowledgements

Keyboard shortcut recording uses [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus (MIT).

## License

[MIT](LICENSE)
