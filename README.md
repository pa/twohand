<img src="docs/icon.png" width="96" alt="">

# Twohand

A Mac app that places windows, switches apps and opens them from the trackpad. One hand holds a key, the other uses the trackpad.

[Website](https://pa.github.io/twohand/) · [Download for Mac](https://github.com/pa/twohand/releases/latest/download/Twohand.dmg)

[![A finger on the trackpad places a window, switches apps and opens others](Artwork/demo.webp)](https://pa.github.io/twohand/)

## What it does

You choose the hotkeys. These are the ones Twohand suggests for the left hand.

| Hold | On the trackpad | Result |
|---|---|---|
| `fn` `control` | Touch a spot, slide to cover more | The window goes to that part of the screen |
| | Swipe two fingers | Half, corner or the whole screen |
| | Tap two fingers | Windows line up on the grid |
| `fn` | Slide on the left half | Switch apps |
| | Slide on the right half | Switch between windows of one app |
| | Tap two fingers on a card | Put it side by side with the next one you pick |
| `fn` `⇧` | Tap a square | Open an app from the Deck |
| | Swipe two fingers | More pages, or plugins to the side |

Once your fingers know the way, you can turn off what a plugin shows on the screen. The gestures stay the same.

You can go on with an app from the Deck. Touch it and let go of `⇧`, then slide on the right half for its windows, or press `control` to place its window.

Let go of the keys to confirm. `Z` undoes the last window change and `Esc` cancels.

## Install

Twohand needs macOS 14 or later and a trackpad. It runs on Apple silicon and Intel Macs.

1. [Download Twohand.dmg](https://github.com/pa/twohand/releases/latest/download/Twohand.dmg) and drag Twohand onto Applications. Open it from there.
2. macOS stops it the first time, because Twohand is not registered with Apple. Click **Done**.
3. Open System Settings > Privacy & Security, scroll down, and click **Open Anyway**. You do this once.

Twohand asks for two permissions:

- **System & App Protection Override** (called Accessibility before macOS 27), to move windows and read your hotkeys. In System Settings, click **+**, choose Twohand, then **Override System Protections**. macOS lists everything this could allow; Twohand only moves windows, reads its hotkeys and the trackpad, and opens your apps.
- **Screen Recording**, only for the window pictures in the switcher. You can leave it off. The pictures never leave your Mac.

Twohand updates itself. You can turn that off or check by hand in Settings > Updates.

## Build it yourself

You need Xcode 26 or later.

```sh
./build.sh       # makes build/Twohand.app
swift test       # gesture tests
swift run smoke  # moves real test windows; needs Accessibility for your terminal
```

macOS ties permissions to the signature. Without a certificate named "Twohand Signing" in your Keychain, it asks for them again after every build.

| Folder | What is in it |
|---|---|
| `Sources/PadKit` | Gestures, window control and the overlay. `GestureMachine` has no side effects, so the tests cover it directly |
| `Sources/twohand` | The app: settings, setup, the tour and the built-in plugins (`Features.swift`) |
| `Sources/film` | Makes the demo video |
| `docs` | The website |

Twohand reads the trackpad through MultitouchSupport, a private Apple framework. A macOS update could break it, and the app cannot be in the Mac App Store.

Changes go through pull requests, and GitHub builds the releases. [CONTRIBUTING.md](CONTRIBUTING.md) has the steps.

What comes next is in [ROADMAP.md](ROADMAP.md).

## License

[MIT](LICENSE)
