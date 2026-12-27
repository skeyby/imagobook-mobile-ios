# ImagoBook

A small native SwiftUI photo and video client for OpenBook, running on iPhone, iPad and macOS. This local prototype signs in using the same browser-based OAuth/PKCE flow as OpenBook Mobile and displays visual posts from your personal timeline.

## Current prototype

- Connect to an OpenBook instance; session credentials stay in Keychain, separately from OpenBook Mobile.
- Browse your personal timeline, with client-side filtering of posts containing image or video attachments and infinite scrolling.
- Post photos and video preview images can use the full HDR range of compatible displays. Home, profiles, hashtags and post detail request the full-size photo supplied by the instance. Pinch to zoom up to 6×, then release to return to the feed. On iPhone and iPad, move both fingers to pan while zooming.
- The sign-in screen shows the full ImagoBook wordmark. Home uses the shorter **Imago** signature. Its title bar slides away while scrolling forward through the feed and returns on reverse scrolling. The account avatar stays at the top right with its menu available.
- View full-width photos with subtly rounded corners and a one-pixel border adapted to light/dark appearance. Post rows have five physical pixels of spacing showing a soft light-gray or charcoal feed background, without author headers or card margins. Swipe horizontally through multi-image posts; image height follows the loaded photo's natural proportions. Previous/next controls also support Mac and accessibility use.
- Videos use the same full-width layout and natural proportions, including mixed photo/video carousels in server order. The selected visible video autoplays muted; tap/click to reveal native playback controls and the audio toggle. Only one video plays at a time; leaving the feed or backgrounding the app stops playback. Returning starts muted. While video controls are open, close them with **×** to restore the post overlays and carousel arrows.
- Refresh the feed and retry failed reads. Posts with content warnings show a strongly blurred first image preview, centered warning text and a tap/click invitation. Reveal the post to use its media, carousel and reactions; no video player is created before confirmation. If the video preview URL is the stream itself, a generic cover is shown instead.
- See the original author's avatar and name in a translucent bottom-left photo overlay. A minimal red heart at bottom-right marks posts you have liked.
- Double tap/click a loaded photo or a video with hidden controls to add or remove a like. Swipes and arrow controls continue to navigate the carousel; likes are shared across all media in the post and follow server-confirmed state.
- The caption sits in a small attached appendix beneath the media, with a visible hairline outline, rounded lower corners and a slightly contrasting fill. Extra space below separates it from the next photograph. It shows up to three lines in the author name’s small text size. Select it to open the post; empty captions use **Apri post**. Home and profiles use the same presentation. Full `@username@domain` mentions and hashtags are highlighted links in previews, post detail, comments and biographies: select a mention for its minimal profile, or a hashtag for its photo/video stream. Ordinary preview text still opens the post. Hashtag pages share the profile layout and can share the tag through the system share sheet. Tap plus to follow a hashtag locally, or select the checkmark and confirm to unfollow. On older instances the gallery and system sharing remain usable even when following is unavailable.
- Post detail shows the selected original photo/video, full Markdown text in the same caption appendix and small font, without a line limit, followed by local publication date and time, optional publishing app and location, any visible quoted post and a paginated comment thread. Select a quote to open the original. Protected quotes show only their warning until you open and reveal the original. Replies stay connected, with missing parents kept visible and indentation capped. Media, video playback, CW gating and confirmed likes reuse the feed components. Back preserves the originating feed and selected photo. A compact text field publishes top-level comments with Markdown and mentions. Drafts stay in memory until sent or discarded. The API does not accept comment uploads.
- Revealed content warnings have an eye-slash control to cover the post again, including its caption and inline video. Posts also re-cover after leaving the viewport; carousel paging and native video fullscreen keep consent while in use.
- Tap the author's avatar/name to open a minimal profile: the display name is the page title, with avatar, handle and biography below it, followed by the same full-width photo/video feed. Profiles reuse Home's carousels, client-side filtering, infinite scrolling and shared like state. Back preserves the originating feed and carousel position. Your own profile uses the same presentation.
- On another profile, select the person-plus icon to follow or request approval. A clock means pending and a checkmark means following. Select the clock to withdraw a request or the checkmark to unfollow. Both actions require confirmation. You can also refresh the status from the same menu. The share menu is also available on your own profile.
- Block someone from **•••** on their profile, post or comment. Confirming removes follows and pending requests in both directions. The red lock on their profile and **Settings → Blocked accounts** let you unblock them after confirmation. Unblocking leaves any incoming block in place and does not restore follows.
- Open **•••** in post detail for sharing options and **Report post**, or use **•••** beside a comment to report that comment. Choose a reason and optionally add up to 1,000 characters for your instance’s moderators. Hidden comments keep their replies without exposing the author or attachments.
- Share from post detail, a profile or a hashtag. In post detail, **Share to everyone** boosts an eligible post to followers after confirmation. Undoing a boost allows a new boost later. **Share on OpenBook** lets you search for one recipient, review the item and add an optional message. Sending requires a verified email and a compatible instance. It preserves existing access rules and leaves earlier messages unread. **Share externally** uses the system share sheet with the post URL, full profile handle or hashtag. ImagoBook does not load chat history or receive shares yet.
- Open **Settings** from the account menu (⌘, on Mac) for your profile, instance rules and contacts, app information, privacy and support. App privacy and support links are also on the sign-in screen. Disconnecting removes the local session. Deleting the OpenBook account affects all clients and requires an emailed code and final confirmation on supported instances.
- The top-right account menu shows your avatar. Inside, select your avatar and display name above **Refresh** to open your own profile using the same profile screen and photo/video feed. The anchored popover sizes to its content, keeping names on one line and truncating only when they exceed the available width.
- Publish photos and videos from the camera or your library, individually or in a carousel. Each item can have its own alternative text. The caption, audience, content warning and optional location apply to the whole post. ImagoBook converts HEIC/HEIF photos to JPEG for upload and leaves the originals in Photos unchanged.
- Upload progress measures the complete multipart request. At 100%, wait for confirmation. Stopping an upload does not retract a post the server already received. The server publishes image-only posts immediately and processes the entire carousel asynchronously if it contains video. Keep the receipt open to check the video status or check the profile later. Drafts are temporary. If the outcome is uncertain, check for duplicates before retrying.

Nested reply creation, comment editing, a general search screen and notifications are deferred. Open post details from the caption or with a single tap/click on a loaded feed photo. Both keep the selected carousel page. Mixed posts retain their original data; the carousel displays image and video attachments, while post detail provides links to audio and other attachments. Video playback depends on formats supported by the platform and offers explicit retry on failure. Remote profiles show posts already known to the instance, including boosts; they are not complete remote archives. Distribution configuration is not included.

The [wordmark and signature](App/Assets.xcassets) adapt to light and dark appearances. The [app icon](App/AppIcon.icon) uses the handwritten “a” and red heart from the wordmark. The [design study](analysis/logo_design/index.html) includes both appearances and small-size previews.

## Photo details and location

ImagoBook displays the camera settings OpenBook supplies for the selected photo. OpenBook strips the original EXIF data when it re-encodes photos. If you enable sharing in your OpenBook account settings, it can publish selected camera details separately. These exclude GPS coordinates. Files served without conversion can retain their original metadata.

Adding a location to a post is optional and off by default. If you choose to share it, ImagoBook sends your current coordinates to the server to find a nearby town. The post shows that town when a match is found.

## Language

ImagoBook follows the system language selected for the app. It supports Italian, English and Finnish, with English as the fallback. The client also requests server messages in that language. Posts, captions, comments and biographies keep their original language. Deleted authors are shown without a profile link or handle.

## Run locally

Use full Xcode with Swift 6 and Icon Composer support. The minimum deployment targets are iOS 17 and macOS 14.

1. Open `ImagoBook.xcodeproj` in Xcode.
2. Select the **ImagoBook** scheme and an iPhone/iPad simulator or **My Mac**.
3. Run with **⌘R**. For Mac, use **Sign to Run Locally** if a signing choice is required. No developer team or distribution profile is checked in.
4. Enter your instance address, such as `social.example.org`, and complete login in the system browser. ImagoBook defaults to HTTPS when you omit the scheme.

HTTPS is required except for loopback HTTP development. The backend must expose the compatible REST API and allow public OAuth client registration. On a physical phone, `localhost` refers to that phone. Disconnecting removes the local session; it does not revoke access remotely.

For physical-device builds, configure your own signing team. ImagoBook uses `it.brancatelli.imagobook.mobile` for its app identifier and OAuth callback scheme; keep the project settings, `App/Info.plist`, `OAuth.swift` and Keychain service aligned if changing identity.

## Development checks

```sh
python3 Scripts/check_api.py
python3 Scripts/check_localizations.py
swift test
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

The contract checker defaults to `../openbook/docs/api/openapi.json`; use `--spec /path/to/openapi.json` for another layout. After reviewing upstream changes and adapting code/tests, `--record` updates the baseline and official fixtures. Tests use simulated transport and do not require a live account.

Unsigned builds verify compilation. Run normally with local signing to exercise browser authentication and Keychain access. The Xcode scheme builds the app; core tests run through SwiftPM.

`App/` contains the SwiftUI app and platform integration. `Sources/OpenBookCore/` contains API, OAuth and feed state. `Tests/OpenBookCoreTests/` contains transport, pagination and session tests. No third-party dependencies are used.

See [architecture](docs/ARCHITECTURE.md), [API coverage](docs/API_COVERAGE.md), [kickoff decisions](docs/KICKOFF.md), [video review](docs/REVIEW_VIDEO.md), [general review](docs/REVIEW_CURRENT.md), [initial review](docs/REVIEW.md) and [agent guidelines](AGENTS.md).
