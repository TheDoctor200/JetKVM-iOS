<p align="center">
  <img src="docs/hero.png" alt="JetKVM for iPhone: control any computer from your iPhone" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-1D4ED8?logo=apple&logoColor=white" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white" alt="Swift 5">
  <img src="https://img.shields.io/badge/UI-SwiftUI-60A5FA" alt="SwiftUI">
  <img src="https://img.shields.io/badge/transport-WebRTC-172554" alt="WebRTC">
  <a href="https://github.com/TheDoctor200/JetKVM-iOS/releases"><img src="https://img.shields.io/github/v/release/TheDoctor200/JetKVM-iOS?include_prereleases&label=release&color=60A5FA" alt="Latest release"></a>
</p>

# JetKVM for iPhone

A native iPhone and iPad client for [JetKVM](https://jetkvm.com) devices. See the screen of any computer your JetKVM is plugged into, and control it with touch, a trackpad, or a keyboard. It works on your local network, through JetKVM Cloud, or over Tailscale.

> This is an unofficial, independent app. It isn't made by or affiliated with JetKVM.

**[Download the latest build](https://github.com/TheDoctor200/JetKVM-iOS/releases)** · [Build it yourself](#building)

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/demo.gif" alt="Switching library layouts and browsing settings" width="260"><br><sub><b>In motion</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/library-snapshots.png" alt="Device library with screen snapshots" width="260"><br><sub><b>Snapshot library</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/library-list.png" alt="Device library as an icon list" width="260"><br><sub><b>Icon list</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/library-dark.png" alt="Device library in dark mode" width="260"><br><sub><b>Dark mode</b></sub></td>
    <td align="center"><img src="docs/screenshots/settings.png" alt="Settings with themes and library layout" width="260"><br><sub><b>Themes, icons & layout</b></sub></td>
    <td align="center"><img src="docs/screenshots/settings-dark.png" alt="Settings in dark mode" width="260"><br><sub><b>Settings, dark</b></sub></td>
  </tr>
</table>

## Features

### Control
- **Two ways to point.** *Direct Touch* clicks where you tap. *Trackpad* mode moves a pointer like a Mac trackpad: it's precise when you move slowly and covers ground on a quick swipe.
- **Gestures you already know.** Tap, two-finger tap for a right-click, tap then drag, pinch to zoom, and two-finger scrolling that keeps gliding when you flick.
- **A full keyboard.** It has a soft keyboard with modifier and function keys, supports hardware keyboards, offers several keyboard layouts, and can paste text to the remote computer.
- **Power and USB controls**, screenshots, and a virtual gamepad overlay.

### Low latency
- **Ultra Performance mode** always shows the newest video frame instead of a queued one, and tunes quality to the connection.
- **The pointer never falls behind.** On a congested link, only your latest position is sent, so the pointer doesn't trail behind your finger. Clicks are never dropped.
- **Touch Prediction** sends the pointer about one frame ahead of your finger, using iOS's own touch prediction.
- **120 Hz input while touching** on ProMotion displays, plus optional *Instant Trackpad Clicks*.

### Connecting
- **Sign in right in the session.** When a JetKVM needs a password, or your saved one stops working, a sign-in card appears instead of a failed connection. It supports Password AutoFill and saves to the Keychain only after the device accepts the password.
- **A connecting screen that shows progress.** The device's last screen comes into focus as each step completes: your iPhone, then the JetKVM, then the computer.
- **Reconnects on its own** after a dropped link, and pauses when a password is needed instead of retrying over and over.

### Library
- **Snapshots or icon list.** See each machine's screen from its last session, or keep compact rows.
- **Favorites, sorting, search**, and an online/offline status for every device.
- **Nearby discovery** finds JetKVMs on your network automatically.
- **Local, Cloud and Tailscale** connections, with passwords stored in the Keychain.

### System integration
- **Live Activity** on the Lock Screen and in the Dynamic Island shows session time, latency and video quality, with Resume and End buttons.
- **Home Screen widgets** for one device or all of them.
- **Siri and Shortcuts:** "Connect to *Studio Mac* with JetKVM".

### Make it yours
- **Four app icons**, including a true **Liquid Glass** icon made in Icon Composer. All of them adapt to dark and tinted Home Screens.
- **11 color themes**, plus light and dark appearance.

<p align="center">
  <img src="docs/app-icons.png" alt="The four app icons: Classic, Liquid Glass, Midnight and Daylight" width="100%">
</p>

## Requirements

- iPhone or iPad running iOS 17 or later
- A [JetKVM](https://jetkvm.com) device
- Xcode 26 or later to build (the app uses iOS 26 APIs where available)

## Installing a release

Each [release](https://github.com/TheDoctor200/JetKVM-iOS/releases) includes an **unsigned** `.ipa`. Install it with a sideloading tool that signs apps with your own Apple ID or certificate, such as AltStore, SideStore or Sideloadly. A `.app.zip` of the same build and SHA-256 checksums are attached too.

## Building

```bash
git clone https://github.com/TheDoctor200/JetKVM-iOS.git
cd JetKVM-iOS
open JetKVM.xcodeproj
```

Choose the **JetKVM** scheme, set your own team under *Signing & Capabilities* for the app and the widget extension, then build and run. Xcode fetches the only dependency, [stasel/WebRTC](https://github.com/stasel/WebRTC), through Swift Package Manager.

> Live Activities, widgets and Siri share data through the App Group `group.com.jetcontrol.app`. If you change the bundle identifier, change the App Group to match in `Shared/AppGroup.swift` and both entitlements files.

## Project layout

| Folder | Contents |
| --- | --- |
| `App/` | The SwiftUI app: views, models, WebRTC, HID and JSON-RPC services, App Intents |
| `App/Icons/` | The alternate app icons, as Icon Composer files |
| `Widget Extension/` | Home Screen widgets and the Live Activity |
| `Shared/` | Code that both the app and the extension use (activity attributes, App Group, snapshots) |
| `Tests/` | A Swift package of unit tests for the protocol, trackpad dynamics, pointer pacing and more |

## Tests

```bash
cd Tests
swift test
```

## Acknowledgements

- [JetKVM](https://github.com/jetkvm/kvm) for the open-source device firmware and protocol
- [stasel/WebRTC](https://github.com/stasel/WebRTC) for the WebRTC binaries

*Screenshots use demo devices with generated desktop images. Icon renders come from Icon Composer.*
