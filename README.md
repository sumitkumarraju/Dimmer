<p align="center"><img src="Site/icon.png" width="88" alt="Dimmer icon"></p>

# Lazy Project — Dimmer

Control your Mac from your iPhone. Adjust the MacBook display and keyboard backlight, change supported BenQ monitor settings, or open a live desktop and use your phone as a mouse and keyboard.

**[Download Dimmer for Mac (.dmg)](https://github.com/sumitkumarraju/Dimmer/releases/download/v1.4.0/Dimmer-Mac-1.4.0-arm64.dmg)** · [Release notes and checksum](https://github.com/sumitkumarraju/Dimmer/releases/tag/v1.4.0)

Install the Mac companion without Xcode, scan its QR code, and add Dimmer to your iPhone. This route needs no AltStore, IPA, App Store download, or iPhone signing renewal.

[Install](#installation) · [Screen remote](#screen-remote) · [Monitor guide](docs/controls.md) · [How it works](#how-it-works) · [Troubleshooting](#troubleshooting) · [Development](docs/development.md)

> [!WARNING]
> Use Dimmer only on a trusted local network. The Mac serves the web app over HTTP. Control and video messages are encrypted, but someone able to change the page in transit could replace its JavaScript. Never forward Dimmer’s ports to the internet. See [network and access](#network-and-access).

<img align="right" src="docs/home.png" width="226" alt="Dimmer test dashboard with MacBook, BenQ, keyboard and remote controls">

## What you can control

- **MacBook** — Brightness, blackout, automatic brightness, True Tone, Night Shift, warmth, resolution and refresh rate on supported models. A display mode preview reverts after 20 seconds unless you keep it.
- **Keyboard** — Adjust the backlight or switch it off independently.
- **External display** — Change brightness on supported DDC/CI monitors. Disconnect or restore an independent display in macOS.
- **BenQ EW270Q** — Browse Picture, Color, Audio, Input, Learn and System. The available controls depend on monitor firmware, input and picture mode.
- **Lights out** — Sleep the displays and turn off the keyboard backlight together. Wake requests display wake and restores the remembered keyboard level.
- **Screen remote** — View an active display and use touch gestures or type from your iPhone. The stream targets 60 FPS during motion.

The screenshot shows a test setup. Controls depend on the hardware macOS detects. [Read the control guide](docs/controls.md) for the differences between blackout, sleep, display disconnection and monitor standby.

<br clear="right">

## Installation

### 1. Install Dimmer Mac

Requires an **Apple silicon Mac running macOS 14 or newer**. Intel Macs are unsupported. Use iOS 17.1 or later for live video in Safari.

1. Download the [DMG from GitHub Releases](https://github.com/sumitkumarraju/Dimmer/releases/tag/v1.4.0). Choose the file ending in `.dmg`.
2. Quit any older copy. Open the DMG and drag **Dimmer Mac** into **Applications**.
3. Eject the disk, open Dimmer Mac from Applications and look for the sun icon in your menu bar.

> [!IMPORTANT]
> This build is ad hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, verify the download against the release checksum first. Only if you trust the app, after attempting to open it, choose **System Settings → Privacy & Security → Open Anyway** if offered. [Apple’s guidance](https://support.apple.com/en-us/102445) explains the risks. Leave Gatekeeper enabled.

<details>
<summary>Optional build from source with Xcode</summary>

Install and launch full Xcode once, then run these commands in Terminal.

```sh
git clone https://github.com/sumitkumarraju/Dimmer.git
cd Dimmer
./Build.command
```

Move the resulting app to Applications. Rebuilding can require fresh macOS permissions.

</details>

### 2. Add Dimmer to the iPhone Home Screen

1. In Dimmer Mac, click **Add web app**. Scan the QR code with the iPhone Camera and open the link in Safari. Allow local network access if prompted.
2. Tap **Share → Add to Home Screen**. Enable **Open as Web App** if offered, then tap **Add**. [Apple’s Safari instructions](https://support.apple.com/guide/iphone/iphea86e5236/ios) show where to find the action.
3. Open the **new Home Screen icon** and tap **Pair this device**. Pairing here matters because a Safari tab and a Home Screen app can have separate storage.
4. Compare the six digits on both devices. Only click **Allow this browser** on the Mac if they match. The invitation expires after five minutes. Click **Add web app** again to start a new one.

Once paired, the app reconnects when opened while Dimmer Mac is running and reachable. The Mac remembers one browser at a time. Approving another browser replaces the previous one.

### 3. Enable live desktop control if you want it

The brightness and display controls work independently of screen sharing.

| On the Mac | What it enables |
| --- | --- |
| **Allow screen recording** | Live desktop video. Approve Dimmer Mac in [Screen & System Audio Recording](https://support.apple.com/guide/mac-help/control-access-to-screen-and-system-audio-recording-mchld6aa7d23/mac). |
| **Allow mouse & keyboard** | Clicks, scrolling, dragging and typing. Approve Dimmer Mac in [Accessibility](https://support.apple.com/guide/mac-help/mh43185/mac). |
| **Allow paired devices** | Remembers permission for paired clients to start a stream while the Mac is awake and unlocked. |
| **Open at login** | Optionally starts the Mac companion when you sign in. |

Reopen Dimmer Mac if macOS requests it. Tap **Screen remote** on the phone. The Mac menu bar shows **Connected** for a paired online client and **Sharing** during capture. The BenQ indicator tracks the external display separately.

## Screen remote

Select an active display at the top and rotate the phone to landscape for a larger view.

| Gesture or control | Result on your Mac |
| --- | --- |
| Tap or double-tap | Click or double-click |
| Touch and hold | Right-click |
| Slide one finger in **Pointer** mode | Move the pointer |
| Select **Drag** or **Scroll** and swipe | Drag an item or scroll a window |
| Pinch, then pan with two fingers | Zoom and reposition the phone view |
| Tap a text field, open **Type**, then **Send** | Enter text in the focused Mac field |
| **Return**, **Delete**, **Tab**, **Esc** or arrows | Send the corresponding key |
| **Done** | Close the stream and keep the pairing |

Leaving the phone app pauses or closes the session. Locking the Mac ends capture. To disable future desktop access, choose **Stop screen remote** from the Mac menu bar. Avoid entering passwords through the remote. Some protected windows and secure fields may be unavailable.

## How it works

```mermaid
flowchart LR
    W["iPhone Home Screen app"] <-->|"Local web connection"| M["Dimmer Mac"]
    N["Optional native iOS app"] <-->|"Bonjour + TLS"| M
    M --> D["MacBook display and keyboard"]
    M -->|"DDC/CI over display cable"| B["Compatible monitor"]
    M --> S["ScreenCaptureKit and H.264 encoder"]
    S -->|"Live frames"| M
```

1. **The Mac hosts the interface.** [WebHost.swift](Mac/WebHost.swift) serves the bundled [Site](Site) files and accepts local browser connections. There is no hosted account, relay, or cloud video service.
2. **Pairing identifies the client.** The phone creates a local key and the Mac checks the approved browser identity. The two sides use X25519 and HKDF-SHA256 to derive session keys. ChaCha20-Poly1305 protects messages. The optional Swift client uses Bonjour and TLS with a separate pairing key.
3. **The Mac executes controls.** [Desk.swift](Mac/Desk.swift) reads hardware state and applies requests. The Mac uses private display and keyboard interfaces, which may change with macOS updates. [EW270Q.swift](Mac/EW270Q.swift) checks the supported monitor codes and ranges before using the bundled m1ddc helper.
4. **Video flows continuously.** [ScreenShare.swift](Mac/ScreenShare.swift) captures the selected screen. [Video.swift](Mac/Video.swift) encodes H.264 with VideoToolbox at up to 60 FPS and a maximum long edge of 1,344 pixels. The phone acknowledges frames so the Mac can limit the backlog. Mouse and keyboard events travel back separately from video frames.

The FPS indicator counts arriving frames. A still screen, network congestion or device load can lower the rate. Dimmer does not capture audio or save desktop video.

## Network and access

| Connection | Purpose |
| --- | --- |
| TCP 57890 | Local HTTP page, app icon and manifest |
| TCP 57891 | WebSocket carrying the browser’s pairing exchange, commands and video |
| `_dimmer-ctl._tcp` | Bonjour discovery for the optional native app |

The browser stores its key locally. The native iPhone app uses Keychain. The Mac stores pairing material in the current user’s Application Support directory. Keep the **native pairing QR code** private. The **Add web app** QR contains a local web address and requires a separate approval.

Use **Forget browser** to revoke a browser, **Web off** to stop the web service, or **Reset pairing** to invalidate both native and web pairings. Turn web access off before joining an untrusted network. The HTTP setup has no authenticated page delivery and has not undergone an independent security review. The Home Screen app needs a reachable Mac even after installation.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The QR link will not load | Confirm both devices are on the same trusted network. Check local network permissions, firewall rules, VPN routing and guest Wi-Fi isolation. |
| The Home Screen icon stopped connecting | If the Mac’s IP address changed, scan the new QR and add the updated icon. A DHCP reservation can keep the address stable. |
| The Mac asks to pair again | Launch from the same icon. Clearing browser data or approving a different browser replaces the remembered pairing. |
| Video appears but touch has no effect | Check Accessibility access for Dimmer Mac and click **Allow paired devices**. |
| The BenQ menu is missing | Check macOS Displays, the monitor input and the cable. Enable DDC/CI. Some docks and adapters block it. |
| The display stays dark | Choose **Restore displays** on the Mac or from the phone’s ••• menu. If the Mac itself is asleep, wake it locally. |
| A selected monitor input disconnected the Mac | Use the monitor joystick to return to the Mac’s input. |

## Development and test coverage

- [Build and test guide](docs/development.md) covers the Swift targets, web bundle and test commands.
- [Web/app.js](Web/app.js) contains the web client. [Phone](Phone) contains the optional native SwiftUI client. [Shared](Shared) defines the requests, display models and monitor options.
- To use the native app, open `Dimmer.xcodeproj`, choose the **Dimmer** scheme, set your development team and a unique bundle identifier, and build to an iPhone running iOS 17 or newer. Use **Show pairing code** on the Mac and scan it inside the native app. Native video requires version 1.4 on both devices.

MacBook brightness, keyboard light, display modes and color settings were tested on physical hardware. A WebKit test with synthetic video measured about 60 incoming FPS. The browser and iPhone simulator both passed gesture and keyboard checks against a test screen. **Physical iPhone Safari performance and the full set of EW270Q menu writes still need verification.** Some monitor features remain available only through the physical menu.

## License

Dimmer is available under the [MIT License](LICENSE). Bundled components retain their own notices, including [m1ddc](Vendor/m1ddc/LICENSE) and the [web dependencies](Site/THIRD_PARTY_LICENSES.txt).
