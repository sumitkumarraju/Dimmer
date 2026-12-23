# Building and testing Dimmer

## Build and verify

Open Dimmer.xcodeproj with Xcode. The Dimmer scheme targets iPhone on iOS 17 or later. The DimmerMac scheme targets Apple silicon on macOS 14 or later. Change the development team and bundle identifiers for a different developer. The Xcode project is included. XcodeGen 2.49.1 is only needed to regenerate it from project.yml.

The Mac resolves private DisplayServices, CoreBrightness and SkyLight interfaces at runtime. macOS updates may affect those controls. It builds the MIT-licensed [m1ddc](https://github.com/waydabber/m1ddc/tree/13d3c78010cf0d6e04cbfd5875cf55c2eaa2d5c7) helper from Vendor/m1ddc. Its license is bundled. The native client uses Bonjour and Network.framework TLS with a pre-shared pairing key. The native app stores its key in Keychain. The Mac stores it in a user-only file in Application Support/Dimmer. There is no cloud service.

Run the link test from the repository root with `swiftc Shared/*.swift Tests/LinkCheck.swift -o /tmp/dimmer-link-check && /tmp/dimmer-link-check`. Run the menu checks with `swiftc Shared/*.swift Mac/EW270Q.swift Tests/MenuFixture.swift -o /tmp/dimmer-menu-check && /tmp/dimmer-menu-check`. The live UI test requires a paired simulator and a running Mac app with a supported brightness control. Pair the simulator via manual entry.

The browser assets in `Site/` are ready to build. To edit JavaScript, run `cd Web && npm ci && npm run build` and rebuild the Mac app. The bundled third-party terms are in Site/THIRD_PARTY_LICENSES.txt. To regenerate menu.json, run `swiftc Shared/Monitor.swift Tests/MenuExport.swift -o /tmp/dimmer-menu-export && /tmp/dimmer-menu-export > Site/menu.json` from the project folder.

## Validation and distribution

The WebKit mobile test used synthetic 1280 × 800 video and an isolated test Mac. It exercised pairing, reload, the display settings, all six monitor pages, click, double-click, right-click, pointer movement, mouse down, drag, release, scrolling, text, Return and exit. During motion it reported about 60 incoming FPS. The native simulator passed the same input checks against a synthetic video source. Run `swiftc -O Shared/*.swift Mac/Video.swift Tests/VideoCheck.swift -o /tmp/dimmer-video && /tmp/dimmer-video` to check the hardware encoder. The simulated monitor sweep covered 754 accepted values and 54 rejected values. A real EW270Q is required to verify monitor writes and mode restrictions.

Real Mac tests included brightness, keyboard lighting, blackout and restore, automatic brightness, True Tone, Night Shift, warmth, resolution preview and refresh-rate rollback. Earlier live tests included BenQ brightness, display reconnect and display sleep/wake. The 60 FPS measurement is a test result on the development Mac. Physical iPhone Safari performance varies and remains to be verified.
