# ImagoBook

A small native SwiftUI photo client for OpenBook, running on iPhone, iPad and macOS. This first local prototype signs in using the same browser-based OAuth/PKCE flow as OpenBook Mobile and displays photographs from your personal timeline.

## Current prototype

- Connect to an OpenBook instance; session credentials stay in Keychain, separately from OpenBook Mobile.
- Browse your personal timeline, with client-side filtering of posts containing image attachments and infinite scrolling.
- View full-width photos with subtly rounded corners and a one-pixel border adapted to light/dark appearance. Posts have three physical pixels of spacing showing the white/light or black/dark feed background, without author headers or card margins. Swipe horizontally through multi-image posts; image height follows the loaded photo's natural proportions. Previous/next controls also support Mac and accessibility use.
- Refresh the feed, retry failed reads and reveal photos protected by content warnings.

Photo details, captions, comments, likes, publication, profiles, search and notifications are deferred. Tapping a photograph does not open a detail screen yet. Mixed posts retain their original data, but this prototype displays only their image attachments. App artwork and distribution configuration are not included.

## Run locally

Requires full Xcode with Swift 6 support. Minimum deployment targets: iOS 17 and macOS 14.

1. Open `ImagoBook.xcodeproj` in Xcode.
2. Select the **ImagoBook** scheme and an iPhone/iPad simulator or **My Mac**.
3. Run with **⌘R**. For Mac, use **Sign to Run Locally** if a signing choice is required. No developer team or distribution profile is checked in.
4. Enter your instance origin, such as `https://social.example.org`, and complete login in the system browser.

HTTPS is required except for loopback HTTP development. The backend must expose the compatible REST API and allow public OAuth client registration. On a physical phone, `localhost` refers to that phone. Disconnecting removes the local session; it does not revoke access remotely.

For physical-device builds, configure your own signing team. ImagoBook uses `it.brancatelli.imagobook.mobile` for its app identifier and OAuth callback scheme; keep the project settings, `App/Info.plist`, `OAuth.swift` and Keychain service aligned if changing identity.

## Development checks

```sh
python3 Scripts/check_api.py
swift test
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

The contract checker defaults to `../openbook/docs/api/openapi.json`; use `--spec /path/to/openapi.json` for another layout. After reviewing upstream changes and adapting code/tests, `--record` updates the baseline and official fixtures. Tests use simulated transport and do not require a live account.

Unsigned builds verify compilation. Run normally with local signing to exercise browser authentication and Keychain access. The Xcode scheme builds the app; core tests run through SwiftPM.

`App/` contains the SwiftUI app and platform integration. `Sources/OpenBookCore/` contains API, OAuth and feed state. `Tests/OpenBookCoreTests/` contains transport, pagination and session tests. No third-party dependencies are used.

See [architecture](docs/ARCHITECTURE.md), [API coverage](docs/API_COVERAGE.md), [kickoff decisions](docs/KICKOFF.md), [initial review](docs/REVIEW.md) and [agent guidelines](AGENTS.md).
