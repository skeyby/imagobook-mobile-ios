<p align="center">
  <img src="docs/images/ImagoBook.png" width="88" alt="">
</p>

<h1 align="center">ImagoBook</h1>

<p align="center">
  A native SwiftUI client for browsing and sharing photos and videos on OpenBook.<br>
  <code>Swift 6</code> · <code>iOS 17+</code> · <code>macOS 14+</code>
</p>

<p align="center">
  <a href="https://apps.brancatelli.it/imagobook/">Website</a> ·
  <a href="docs/USER_GUIDE.md">User guide</a> ·
  <a href="https://apps.brancatelli.it/imagobook/support/">Support &amp; FAQ</a> ·
  <a href="https://apps.brancatelli.it/imagobook/privacy/">Privacy</a>
</p>

<p align="center">
  <img src="AppStore/1.0.0/Screenshots/iPhone/en/01-feed-en-Medium.jpg" width="31%" alt="Home feed with full-width waterfall photos and carousel controls">
  <img src="AppStore/1.0.0/Screenshots/iPhone/en/02-detail-en-Medium.jpg" width="31%" alt="Post detail with the full caption, camera settings, location and comments">
  <img src="AppStore/1.0.0/Screenshots/iPhone/en/03-compose-en-Medium.jpg" width="31%" alt="New post with a flower photo, alternative text, caption and audience controls">
</p>

## About

ImagoBook brings the photos and videos from your personal OpenBook timeline
to iPhone, iPad and Mac. It filters posts on your device so you can browse
full-width images, then open a post when you want to join the conversation.

OpenBook is part of the Fediverse, a network of independently run servers.
Your server, also called an *instance*, determines which posts and profiles
you can see, including those from other servers.

You sign in through your instance in the system browser. Your password stays
with the instance. ImagoBook stores access and refresh tokens in Keychain.

## Features

- **Browse photos and videos.** Swipe through carousels, pinch to zoom and
  view HDR photos on compatible displays. Videos start muted.
- **Explore a photograph.** Tap a photo to read the full caption and see
  the camera, lens, exposure settings and location when available.
- **Search.** Find profiles, hashtags and media posts from the account menu.
  Browse the photo and video grid or follow a profile or hashtag.
- **Publish.** Take a photo, record a video or choose from your library.
  Add alternative text to each item and a shared caption to the whole post.
- **Interact and share.** Double-tap to like, write a comment, boost a post
  or send it privately to someone on OpenBook.
- **Privacy and safety.** Choose who can see your post, add a content
  warning, report posts or comments and manage blocked accounts.
- **Language and accessibility.** Use English, Italian or Finnish with
  light and dark appearances, Dynamic Type and VoiceOver.

Some features depend on your instance. See the [user guide](docs/USER_GUIDE.md)
for instructions and [current limitations](docs/USER_GUIDE.md#current-limitations).

## Getting started

You need an account on an OpenBook instance that supports the REST API and
public OAuth client registration. To build ImagoBook, use a Mac with full
Xcode, Swift 6, Icon Composer support and the SDK for your target platform.
The project uses Apple frameworks and has no third-party package dependencies.

1. Clone this repository and open `ImagoBook.xcodeproj` in Xcode.
2. Select the **ImagoBook** scheme and an iPhone or iPad simulator, or **My Mac**.
3. Press **⌘R**. For a physical device, [configure signing](docs/DEVELOPMENT.md#identity-and-distribution) first.
4. Enter your instance’s hostname, such as `social.example.org`. ImagoBook assumes HTTPS.
5. Choose **Sign in with OpenBook** and authorize the app in the browser.

### Apple TV prototype

Select the **ImagoBookTV** scheme and an Apple TV destination running tvOS 18
or later. This separate target uses its own session. Sign in to
watch your Home slideshow. Photos stay on screen for 12 seconds and videos
play muted. Posts with content warnings are skipped.

Use Left and Right to browse and Play/Pause to pause or resume. Press Select
once for the caption or twice to like or unlike the post without pausing.
A red heart shows your like on every slide of that post. Press Back to open
the menu and choose **Show** to switch between Timeline, World and a followed hashtag.
Refresh reloads the selected feed. Each launch starts on Timeline.
Auto-refresh checks for changes every 5, 15 (default), 30 or 60 minutes at
the next slide boundary. The app remembers the interval and reloads the
feed at the end of each run, even if the interval hasn’t elapsed.

## Documentation

| Guide | What you’ll find |
| --- | --- |
| [User guide](docs/USER_GUIDE.md) | Browsing, publishing, photo details, sharing and account safety |
| [Development](docs/DEVELOPMENT.md) | Project layout, API contract, localization and signing |
| [Validation](docs/VALIDATION.md) | Automated tests, platform builds and interactive checks |
| [Architecture](docs/ARCHITECTURE.md) · Italian | Sessions, navigation, shared feeds and media playback |
| [API coverage](docs/API_COVERAGE.md) · Italian | Supported operations and compatibility with older instances |
| [App Store](AppStore/README.md) | Demo screenshots, capture tools and submission checklist |

## Contributing

Keep changes focused and include relevant tests. For API work, check the
upstream contract first. Follow the [repository conventions](AGENTS.md)
for shared views and session security. In pull requests, distinguish
automated checks from simulator, physical device and live-server testing.

## Privacy, support and license

| Language | Website | Help | Privacy |
| --- | --- | --- | --- |
| English | [ImagoBook](https://apps.brancatelli.it/imagobook/) | [Support & FAQ](https://apps.brancatelli.it/imagobook/support/) | [Privacy policy](https://apps.brancatelli.it/imagobook/privacy/) |
| Italiano | [ImagoBook](https://apps.brancatelli.it/it/imagobook/) | [Assistenza e FAQ](https://apps.brancatelli.it/it/imagobook/support/) | [Informativa privacy](https://apps.brancatelli.it/it/imagobook/privacy/) |
| Suomi | [ImagoBook](https://apps.brancatelli.it/fi/imagobook/) | [Tuki ja usein kysytyt kysymykset](https://apps.brancatelli.it/fi/imagobook/support/) | [Tietosuojaseloste](https://apps.brancatelli.it/fi/imagobook/privacy/) |

For account access or moderation, contact your instance administrator.
For help with the app, use the support links above.

ImagoBook is licensed under the [GNU General Public License, version 2](LICENSE).
