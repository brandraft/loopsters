# loopsters

loopsters is a free and open source, unofficial iOS client for [Lobsters](https://lobste.rs). Built with SwiftUI, it is built as an everyday companion and coffee time scrolling app.

> loopsters is an independent project and is not affiliated with or endorsed by lobste.rs.

## Requirements

- iOS 26.0+ (iPhone and iPad)
- Xcode 26+ (Swift 6)

## Building from source

1. Clone the repository:
   ```bash
   git clone https://github.com/brandraft/loopsters.git
   cd loopsters
   ```
2. To run on a physical device, copy the local signing template and add your own Apple Developer Team ID:
   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```
   Open `Loopsters.xcodeproj` in Xcode, update the bundle identifier if needed, and run the `Loopsters` scheme.
3. To run the Swift package tests:
   ```bash
   cd Packages/LoopstersKit
   swift test
   ```

## Privacy

loopsters has no analytics, ads, or third-party tracking. Your device connects directly to lobste.rs, and optionally to linked article domains for site icons (which can be switched off in Settings under Reading). See [`PRIVACY.md`](PRIVACY.md) for full details.

## License

- **Source code:** Licensed under the MIT License. See [`LICENSE`](LICENSE).
- **Artwork and visual assets:** The app icons under `App/Resources/Assets.xcassets` and the Claw mark in `Packages/LoopstersKit/Sources/LoopstersDesign/ClawMark.swift` are owned by Brandraft. All rights reserved; reuse requires permission and attribution.
- **Bundled fonts:** `Instrument Serif`, `Newsreader`, and `IBM Plex Mono` under `App/Resources/Fonts/` are licensed separately under the SIL Open Font License 1.1.
