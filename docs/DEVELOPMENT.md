# Developing ImagoBook

[Project home](../README.md) · [Validation](VALIDATION.md) · [Repository conventions](../AGENTS.md)

## Local setup

Use full Xcode with Swift 6, Icon Composer support and the SDKs for your
target platforms. The minimum deployment targets are iOS 17 and macOS 14.
Open `ImagoBook.xcodeproj`, select **ImagoBook**, choose an iPhone or iPad
simulator or **My Mac**, and press **⌘R**. If Xcode asks for local Mac
signing, choose **Sign to Run Locally**.

For [sign-in](USER_GUIDE.md#sign-in), use an account on a reachable OpenBook
instance with REST access and public OAuth client registration. Hostnames
default to HTTPS. HTTP is accepted only for loopback development addresses.
On a physical phone, `localhost` points to the phone itself.

The system browser handles OAuth Authorization Code with PKCE. The instance
handles the password and the app keeps tokens in Keychain. Keep authenticated
requests on the verified instance and fetch media without API credentials.
See [Architecture](ARCHITECTURE.md) for session and navigation boundaries.

## Repository layout

| Path | Purpose |
| --- | --- |
| [App](../App/) | SwiftUI screens, camera, media playback, browser authentication and Keychain |
| [OpenBookCore](../Sources/OpenBookCore/) | Models, REST transport, OAuth, feed state and mutations |
| [Core tests](../Tests/OpenBookCoreTests/) | Simulated transport, pagination, session tests and fixtures |
| [Localization](../Localization/) | Interface and permission string catalogs |
| [Scripts](../Scripts/) | OpenAPI and localization checks |
| [Xcode project](../ImagoBook.xcodeproj/) | App and core framework for iOS and macOS |
| [App Store](../AppStore/README.md) | Synthetic demo, screenshot tools and release checklist |

Keep SwiftUI and platform integration in App. Home, profiles and hashtags
use the same media feed. Filter each server page locally while preserving
its continuation. Reuse carousel selection, content warnings and confirmed
likes when opening post detail. Update Xcode file references and build
phases when adding or removing sources. SwiftPM discovers files automatically.

## API contract

The upstream OpenAPI document is authoritative. The checker defaults to
`../openbook/docs/api/openapi.json`. Building the app and running the core
tests do not require a separate server checkout.

```sh
python3 Scripts/check_api.py
```

For another layout, pass `--spec /path/to/openapi.json`. Compare upstream
changes with the [reviewed baseline](api-baseline.json) and
[API coverage](API_COVERAGE.md). Review fields, errors, authentication and
pagination, then adapt the client and tests. Only after that review, use
`--record` to update the baseline and official fixtures. Inspect the diff
and repeat the checks.

## Builds and tests

The Xcode scheme builds the app. SwiftPM runs the core tests against
simulated transport and bundled fixtures. The [validation guide](VALIDATION.md)
covers both platforms and the interactive checks that require a running app.

## Localization

Keep interface text, VoiceOver labels and permission prompts in the English,
Italian and Finnish catalogs. English is the fallback. The client requests
server messages in the app language. The [SwiftPM plugin](../Plugins/CompileCatalog/)
compiles the shared string catalog for command-line builds.
Run `python3 Scripts/check_localizations.py` after copy changes.

## Identity and distribution

For a physical device, select your own development team and a bundle ID
you can sign in **Signing & Capabilities**. Check Debug and Release separately.
The checked-in iOS distribution configuration is specific to the maintainer.
Keep local signing changes out of unrelated pull requests.

If you change the app identity, keep the bundle identifier, URL scheme in
[Info.plist](../App/Info.plist), callback and redirect URI in
[OAuth.swift](../Sources/OpenBookCore/OAuth.swift) and service in
[KeychainStore.swift](../App/KeychainStore.swift) aligned. Keep these
distinct from OpenBook Mobile. Never commit signing keys or credentials.

Follow the [submission checklist](../AppStore/Release.md) for distribution.

### App icon

[AppIcon.icon](../App/AppIcon.icon) contains the handwritten “a” and heart.
The [asset catalog](../App/Assets.xcassets/) provides the full sign-in
wordmark and shorter Home signature in light and dark variants. The README
uses a [PNG preview](images/ImagoBook.png) from the compiled app. Refresh it
when the icon changes. See the [design study](../analysis/logo_design/index.html)
for earlier variations.

## Project history

The [kickoff notes](KICKOFF.md) distinguish decisions from proposals.
See the [initial review](REVIEW.md), [general review](REVIEW_CURRENT.md)
and [video review](REVIEW_VIDEO.md) for historical findings.
