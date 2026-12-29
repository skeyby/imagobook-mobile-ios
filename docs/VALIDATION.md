# Validation guide

[Project home](../README.md) · [Development](DEVELOPMENT.md) · [User guide](USER_GUIDE.md)

## Automated checks

Run from the repository root with full Xcode selected.

```sh
python3 Scripts/check_api.py
python3 Scripts/check_localizations.py
swift test
git diff --check
```

For a different server checkout, [specify the OpenAPI file](DEVELOPMENT.md#api-contract).
Core tests use simulated responses. They require no account and make no
changes to a live instance.

## Platform compilation

```sh
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -quiet -project ImagoBook.xcodeproj -scheme ImagoBook \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

These builds check compilation only. Use a normally signed app to verify
browser callbacks, Keychain persistence and platform permissions.

## Interactive smoke tests

Use a dedicated test account and content you can safely change. Test the
affected platforms, including narrow windows, iPad rotation and pointer or
keyboard controls on Mac.

1. **Session.** Enter a hostname without a scheme, cancel browser sign-in,
   then complete it. Relaunch and check the account menu and own profile.
   Disconnect and verify that the previous account’s content disappears.
2. **Feed.** Scroll past pages containing only text. Check that media keeps
   loading in order without duplicates. Verify refresh in Home, a profile
   and a hashtag. After a network failure, retry explicitly.
   In Search, compare All with the individual tabs. Check a sparse category,
   text-only pages, a warning without a reason, a wide thumbnail at the end
   of a row and returning from detail after scrolling. Repeat with the keyboard
   open and after resizing the window.
3. **Carousel.** Mix portrait, landscape and video items. Alternate arrows,
   swipes and interrupted gestures. Check that the counter, height and
   selected item agree. Open a photo or the caption, then go back and
   verify the feed position. Pinch and double-tap without opening detail.
4. **Media.** On compatible hardware, compare SDR and HDR photos. Check
   muted autoplay, sound, fullscreen, scrolling offscreen and backgrounding.
   Confirm that only one video plays at a time in feeds. In Posts search,
   verify simultaneous silent playback of visible videos, including stopping
   when scrolled offscreen, opening detail or backgrounding the app.
5. **Post detail.** Check three-line previews, full Markdown captions,
   linked mentions and hashtags, and EXIF fields that change with the
   selected photo. Check missing metadata, quotes and paginated comments.
6. **Publishing.** On a physical device, test the camera and library,
   permissions, HEIC conversion, a mixed carousel, per-item alt text,
   shared caption, audience, warning and location. Verify upload errors
   and video processing. Check for an existing post before retrying an
   uncertain submission.
7. **Accessibility.** Check all three languages, light and dark appearances,
   larger text, VoiceOver and Reduce Motion. Make sure long names and
   captions leave the controls usable.

### Sharing, moderation and account safety

- Check likes across feeds and detail. Try following a profile and hashtag,
  withdrawing a pending request and confirming an unfollow.
- Verify warning covers with and without a reason. Check that protected
  captions, playback and comments stay hidden until revealed. Cover the
  post again manually and by scrolling it out of view.
- Check external sharing, private recipient selection and boost confirmation.
  Use only designated test recipients for sends.
- Check reporting, blocking and unblocking with test fixtures or an authorized
  test instance. Verify cancellation before any destructive action. Reserve
  account deletion for an explicitly authorized disposable account.

## Distribution checks

Review [App Store materials](../AppStore/README.md) for personal information
and verify the [submission checklist](../AppStore/Release.md). Test the
signed distribution build on hardware. Never distribute a screenshot build.

## Reporting results

List commands and outcomes, device or simulator models, OS versions and
any checks skipped. Distinguish simulated API tests, compilation, interactive
checks, live-server changes and distribution signing.
