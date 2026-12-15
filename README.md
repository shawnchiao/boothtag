<p align="center"><img src="docs/images/logo.svg" width="128" alt="Boothtag logo"></p>

# Boothtag

A macOS menu bar app that gives each of your Spaces (desktops) a name, a color and an icon, and lets you jump to any of them by typing.

**[Choose a download for your Mac](#install)** · [First steps](#use) · [Mission Control on macOS 27](#mission-control-on-macos-27) · [Build from source](#build-from-source) · [How it works](#how-it-works) · [Privacy](#privacy)

![Space names in Mission Control](docs/images/mission-control.png)

## Features

- **Names, colors and icons for each Space**, shown in Mission Control and in the menu bar. An icon can be an SF Symbol or an emoji.
- **Quick Switcher** (⌃⌥Space): type a Space's name and press ↩ to jump there.
- **Jump back** to the previous Space (⌃⌥Tab).
- **A shortcut for any Space**, if you want one.
- English and Traditional Chinese (follows the system language).

![Quick Switcher](docs/images/quick-switcher.png)

## Install

Boothtag needs macOS 14 or later. Choose **Apple menu → About This Mac** to check your macOS version.

| Your macOS version | Recommended download |
| --- | --- |
| macOS 27 | [Boothtag 0.1.3](https://github.com/shawnchiao/boothtag/releases/download/v0.1.3/Boothtag-0.1.3.dmg) |
| macOS 14, 15, or 26 | [Boothtag 0.1.0](https://github.com/shawnchiao/boothtag/releases/download/v0.1.0/Boothtag-0.1.0.dmg) |

Both downloads include Apple silicon and Intel builds. Version 0.1.3 adds trackpad previews and keyboard confirmation in Mission Control on macOS 27. We tested it on macOS 27.2.1 and recommend 0.1.0 for earlier systems.

1. **Download** the disk image for your macOS version from the table above.
2. **Open the disk image** and drag Boothtag into the Applications folder.
3. **Open Boothtag** from Applications. It is signed and notarized by Apple, so it opens like any other app. Look for its icon in the menu bar.
4. **Follow the setup guide** that opens. It walks you through three macOS settings:
   - **Accessibility**: turn on Boothtag. It needs this to change Spaces for you.
   - **Automatically rearrange Spaces**: turn it off, so each name stays on its Space.
   - **"Switch to Desktop" shortcuts** (recommended): turn them on, so Boothtag can jump straight to any Space on any display.

## Use

1. **Name your Spaces.** Click Boothtag in the menu bar and choose **Edit Spaces…**. Give each Space a name, and if you like a color and an icon.
2. **Jump.** Press **⌃⌥Space**, type part of a name, and press **↩**.
3. **Jump back.** Press **⌃⌥Tab** to return to the Space you were just on.
4. **See the names in Mission Control.** Open Mission Control: each Space is labeled with its name.

You can change both shortcuts, and give any Space its own, in **Settings**.

### Mission Control on macOS 27

Swipe between Spaces on a trackpad to highlight the destination in the name bar. When the previews are expanded and centered, the blue outline follows the same selection. Swipe back before lifting your fingers to retract the preview. macOS controls the gesture and the window animation. Trackpad previews work without desktop shortcuts.

Press **Esc**, **Return**, or **keypad Enter** to leave Mission Control on the highlighted Space, even during a switch. If your fingers are still swiping, Boothtag locks in the selection at the key press and opens it as you lift your fingers. This works with the desktop previews expanded or collapsed.

To switch quickly with Control + Left or Right Arrow, enable **Switch to Desktop** shortcuts for every desktop on the focused display. Keep the pointer on that display. The highlight follows each key press. Boothtag sends the latest destination when you release Control or pause for 180 ms. If a Space has no direct shortcut, including a full-screen app, macOS handles the arrow keys.

If the previews shift sideways on the first switch, try **Settings → General → Mission Control → Center previews on hover (experimental)**. This option is off by default. It briefly moves the pointer out of the preview row and back to trigger centering before you switch.

## Update

Quit Boothtag from its menu, download the [recommended disk image for your macOS version](#install), and drag Boothtag into Applications again, replacing the old copy. Your names, shortcuts and the Accessibility permission stay as they are.

## Uninstall

Quit Boothtag, then:

```sh
rm -rf /Applications/Boothtag.app ~/Library/Application\ Support/Boothtag
defaults delete io.github.shawnchiao.Boothtag
```

Remove Boothtag from **System Settings › Privacy & Security › Accessibility** too.

## Build from source

If you would rather build Boothtag yourself:

1. **Install Xcode 26** from the Mac App Store, then open it once and let it finish setting up.

2. **Install XcodeGen** with [Homebrew](https://brew.sh):

   ```sh
   brew install xcodegen
   ```

3. **Download and build Boothtag** in Terminal:

   ```sh
   git clone https://github.com/shawnchiao/boothtag.git
   cd boothtag
   xcodegen generate
   xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -configuration Release -derivedDataPath build build
   ```

   The last line ends with `** BUILD SUCCEEDED **`.

4. **Move it to Applications and open it**:

   ```sh
   cp -R build/Build/Products/Release/Boothtag.app /Applications/
   open /Applications/Boothtag.app
   ```

A build you make yourself is signed ad hoc, so macOS treats every rebuild as a new app. If the setup guide asks for Accessibility again after a rebuild, go to **System Settings › Privacy & Security › Accessibility**, remove Boothtag with **−**, then turn it on again. See [Signing](#signing) to avoid this.

## Development

```sh
xcodegen generate
xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -derivedDataPath build/DerivedData build
xcodebuild -project Boothtag.xcodeproj -scheme Boothtag -derivedDataPath build/DerivedData test
```

The `.xcodeproj` is generated, so it is not in git. Change `project.yml` instead.

### Signing

The app is signed ad hoc by default, which needs no Apple account. To keep the Accessibility permission across rebuilds, sign with your own team (a free Apple ID's Personal Team works):

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
# then set DEVELOPMENT_TEAM in Config/Local.xcconfig
```

`Config/Local.xcconfig` is ignored by git.

### Releasing

`scripts/release.sh` builds, signs and notarizes `build/release/Boothtag-<version>.dmg`, taking the version from `project.yml`. It needs a paid Apple Developer account, a Developer ID Application certificate, your team in `Config/Local.xcconfig`, and notary credentials saved once:

```sh
xcrun notarytool store-credentials boothtag-notary --apple-id <your Apple ID> --team-id <your team ID>
```

Then:

```sh
scripts/release.sh
gh release create v<version> build/release/Boothtag-<version>.dmg
```

## How it works

- `CGSCopyManagedDisplaySpaces` and `CGSGetActiveSpace` list displays and Spaces. Settings are keyed by each Space's uuid.
- Switching sends the user's own Mission Control shortcuts, read from `com.apple.symbolichotkeys`, with `CGEventPost`.
- Mission Control labels are placed by reading the accessibility tree of the process that draws Mission Control: the Dock, or WindowManager on macOS 27.
- On macOS 27 the label windows are also put in a window-server space of their own (`CGSSpaceCreate`, `CGSAddWindowsToSpaces`), so that they stay still while Spaces change. When the preview row is in position, Boothtag temporarily draws the target thumbnail’s border alongside its highlighted name while macOS catches up. The transparent overlay passes clicks and drags through to Mission Control. The preview images themselves are drawn by macOS.

The `CGS` functions are private macOS APIs. Boothtag uses them to read the list of Spaces and place its own label windows. Your Spaces, other apps' windows and System Integrity Protection stay unchanged. Because they are private, a macOS update can break them, and the app cannot be sandboxed or sold on the Mac App Store.

## Privacy

Boothtag makes no network connections. Your names, colors and icons are stored in `~/Library/Application Support/Boothtag/spaces.json`. Shortcuts and preferences are stored in the app's UserDefaults.

On macOS 27, while Mission Control is open with Space names enabled, Boothtag checks for the system shortcuts that move one Space left or right. When every Space on the focused display has a direct desktop shortcut and the pointer is on that display, Boothtag handles these presses and sends the shortcut for the most recently selected desktop. This keeps rapid direction changes from landing on an intermediate desktop. Otherwise macOS handles the shortcuts directly.

Boothtag also observes horizontal Space swipes while the same Mission Control overlay is active. It reads gesture progress and release velocity from private macOS event fields. Gestures pass through unchanged. Boothtag handles Escape, Return, and keypad Enter (including while Control is held) by pressing the highlighted Space's Accessibility button. Other keys, mouse clicks, and scrolling pass through and cancel queued navigation. Boothtag does not record keystrokes, gestures or pointer activity.

## Acknowledgements

Keyboard shortcut recording uses [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus (MIT).

## License

[MIT](LICENSE)
