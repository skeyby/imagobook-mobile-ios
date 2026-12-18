# Agent guidelines

## Scope and structure

- Build ImagoBook, a native SwiftUI client for the OpenBook REST backend, centered on photos, carousels, captions and social interactions. Support iPhone, iPad and macOS. Initial technical targets follow OpenBook Mobile: iOS 17, macOS 14 and Swift 6.
- The current local prototype covers the sibling app's login flow, a personal photo/video timeline and minimal author profiles, with full-width media, horizontal carousels, author overlays and post likes toggled by double tap/click. Profiles use the display name as the page title and show avatar, handle and biography below it, without repeating the name, a cover or additional fields; reuse the Home feed components, video playback and shared like state for their media lists. Photo/post details and other interactions are deferred. Record confirmed decisions, proposals and open questions separately in `docs/KICKOFF.md`; proposed features are not approved implementation scope.
- Keep user-facing copy in Italian unless the task explicitly changes localization. Keep this file and the README in English. Product discussion and kickoff notes may be in Italian.
- Put screens and platform integration in `App/`; keep `Sources/OpenBookCore/` independent of SwiftUI. Test core behavior in `Tests/OpenBookCoreTests/` using simulated transport and fixtures.
- Preserve the sibling OpenBook Mobile client's general application structure and use it as a reference for API, authentication and tested state management. Make ImagoBook's presentation photo-centric, with comments and conversation shown in the photo/post detail rather than inline in feeds. Do not introduce a shared package or modify sibling repositories without an agreed task.
- Prefer Apple frameworks and existing abstractions. Do not introduce dependencies, generators or broad refactors without a concrete need.
- Give ImagoBook its own bundle identifier, OAuth callback scheme/redirect URI and Keychain namespace. Do not copy the sibling app's identity, signing configuration or credentials.
- When adding or removing sources, update the Xcode project references and build phases. SwiftPM discovers sources automatically.

## Read the current contract

- Treat the upstream OpenAPI document in the sibling `openbook/docs/api/openapi.json` as authoritative. Reread it at the start of API work and before completing an integration; do not infer endpoints from the web UI or the sibling client's models.
- Run `python3 Scripts/check_api.py`. The default spec is in a sibling OpenBook checkout; use `--spec /path/to/openapi.json` for another layout. Never hardcode a contributor's absolute path.
- Review affected operations, required/optional fields, errors, security and pagination. Adapt implementation and tests before using `--record` to update the baseline and official fixtures. Never advance the baseline merely to silence a failure.
- Do not change the server repository to accommodate a client implementation. Record missing capabilities and discuss any backend work separately.
- Preserve unknown/optional values and distinguish unavailable counts from zero. Descriptive roles and account types do not grant client-side privileges.
- Document implemented feature semantics in architecture and API coverage documents as the app grows. Do not turn this file into an endpoint inventory.

## Security and session boundaries

- Use system-browser Authorization Code authentication with PKCE S256 and fresh random state/verifier values. Validate callback and state before exchanging the code. Never collect passwords or embed a client secret.
- Store access and refresh tokens only in Keychain. Public client IDs and instance origins may use preferences. Never log credentials or put them in fixtures, documentation or Git.
- Reuse public client registration per instance. Serialize refreshes and retain the previous refresh token when rotation is omitted. Terminal authentication failures must require reauthentication rather than repeated use of invalid credentials.
- Require HTTPS except loopback HTTP for development. Do not weaken TLS verification or ATS globally.
- Credential-bearing API calls must not follow redirects. Validate the authenticated origin, path and source before sending a Bearer token to a pagination URL. Server-provided links and media URLs are not trusted API destinations.
- Keep authenticated API transport ephemeral, without persistent private-response caching or cookies. Media loads must not receive API credentials; use system cache policies rather than a custom persistent image cache unless explicitly required.
- Reset account-specific state on session changes and reject stale asynchronous results. Disconnect means local removal unless the API explicitly supports remote revocation.

## State, pagination and mutations

- Share post identity, detail and mutation state across the photo feed, profile grid, collections and notifications as these features are introduced. Keep one scrolling container per feed and preserve the originating feed, position and Back navigation.
- Keep source-specific pagination isolated. Preserve cursor strings, timestamp precision and time zones exactly; never derive API cursors from display dates. Follow validated post continuation links and use the documented person cursor rules.
- Photo/video feeds must filter posts client-side: request ordinary paginated post lists and retain posts with at least one `image/*` or `video/*` attachment. Inspect attachment media types, not author avatars, previews or Markdown images. Preserve the order of supported visual attachments in mixed carousels and retain all attachment metadata in the model.
- Keep server pagination unchanged and apply the image/video filter to each fetched page. For example, a server page of 20 posts may append only 3 visible posts. Present a continuous infinite-scrolling list and load the next server page as needed, following its original continuation. If a page contains no matching media and has a continuation, continue automatically; do not introduce a page-scan limit or a manual continuation button. No server-side media filter or backend change is part of this design.
- Infinite scrolling must serialize requests, deduplicate identifiers and stop on empty server pages or repeated cursors/links. After errors, require explicit retry; provide a restart when a cursor is invalid.
- Keep original authorship separate from boost context. Determine ownership using the authenticated identity and original author, never the person who shared a post. Keep account types such as `application` visible.
- Serialize changes to the same resource. Use server-confirmed state and counts; never invent optimistic counters or treat 404 as successful mutation.
- Do not automatically replay writes. Handle uncertain outcomes explicitly, preserve drafts, and warn about duplicate publication before another POST. A confirmed creation remains successful even if its representation cannot be decoded. Acceptance for video processing is not confirmed publication.
- Send only documented fields. Preserve unsupported fields when editing, respect empty responses, and require confirmation for destructive actions or discarding drafts. Do not persist draft content automatically.
- Shared mutation state must protect newer writes from older reads. Keep deletion tombstones for the session and preserve feed/boost context when applying detail responses.

## Presentation and accessibility

- Respect content warnings before showing protected text, media or custom emoji. In feeds, the user-approved exception is a strongly blurred image preview of the first visual attachment, with warning text and a centered reveal invitation. Load only that first `mediaPreviewUrl` before consent; for video, use it only when distinct from the original stream URL, otherwise keep the generic cover. Never create a player, clear carousel, other attachments, author overlay, alt text or reaction controls behind the cover. The whole cover is a native accessible button, with a fallback if the preview fails.
- A content-warning reveal applies to the warning and attachments shown. Changed warning text or attachments after a refresh require a fresh reveal; the first preview may load blurred again, while the clear carousel and other changed media remain gated.
- Identify the signed-in person through `/me`, never from feed authors or boosts. The account menu shows their avatar and display name, linking to the same minimal profile screen used for other people. Use the username only as a fallback for an empty display name. Keep the menu name on one line, expanding the anchored popover within the available width and truncating only if necessary. Reset identity metadata on session changes and reject old reads.
- The Home heading reads "Imago". Hide its title bar when scrolling forward and show it on reverse scrolling, respecting Reduce Motion. Keep the account button floating independently at the top-right, including when the title is hidden. Header visibility must not change the feed viewport or carousel height; ignore edge bounce and tiny direction fluctuations.
- The prototype feed shows full-width photographs with 3 physical pixels of vertical spacing between posts (`3 * pixelLength`), revealing the feed's white background in light mode or black background in dark mode. Show the original author's avatar and name in a translucent bottom-left overlay and a minimal red heart at bottom-right only for liked posts. Keep headers, captions and card margins out of the feed. Retain share context in the model for the future detail screen.
- Double tap/click on a loaded image toggles the post's like. Keep this gesture independent of carousel swipes and arrow controls, and provide an equivalent accessibility action. Share confirmed reaction state per post across all photos, serialize writes, and require a read before another write after uncertain outcomes.
- Match the sibling client's subtle media styling: 4-point rounded corners and an inset border one physical pixel wide (`pixelLength`), using its light/dark adaptive primary-color opacities. Keep the border noninteractive and preserve the full-width layout.
- Size loaded photos from their actual aspect ratio at the available width. Optional API dimensions may guide loading placeholders but must not leave loaded images letterboxed in a square fallback.
- Present videos at full width using their actual presentation aspect ratio, with the same spacing, border and corner styling as photos. Use native AVKit controls revealed on tap/click and an explicit audio toggle. Autoplay only the selected, sufficiently visible video, initially muted; share one player across feeds and profiles. Release offscreen playback, pause/mute in background, reset on session changes and never send API credentials to media. Keep double tap/click for likes when controls are hidden; native controls take precedence while open. Preserve native fullscreen playback during its transition and offer explicit retry after media errors.
- Preserve the server's attachment order and alternative descriptions. A carousel represents one post with multiple attachments, not separate posts. Do not silently drop unsupported media or crop/transform upload originals without an explicit product decision and user action.
- Distinguish display cropping in a grid from full-media viewing. Keep originals accessible in the viewer; handle missing dimensions, loading failures and mixed attachment types explicitly.
- Use native Markdown parsing and layout for captions, comments and biographies. Preserve line breaks and literal code, validate link schemes, and never add authentication to external links. Markdown images remain explicit linked alt text rather than implicit downloads.
- If reusing custom emoji support, use the map belonging to that text. Preserve attributed styles and readable fallbacks; bound downloads and decoding work. Do not fetch a full profile for every author reference.
- Reuse media viewing components across entry points. Preserve zoom/pan bounds, an accessible close action, loading/error states and explicit retry. Keep carousel paging and image zoom gestures usable together.
- Keep a single authoritative carousel selection for the displayed photo, swipe gestures, arrow controls and counter. Use native page controls on each platform; avoid coupling page selection to a scroll offset while the selected photo changes the container height. Verify swiping and arrows with different image proportions and missing API dimensions.
- Constrain media to available width before clipping and bound concurrent loading/decoding work. Support Dynamic Type, light/dark appearance, Reduce Motion and VoiceOver. Accessible labels must retain meaningful metadata and actions, including carousel position.
- Adapt navigation and layout to iPhone, iPad and Mac. Do not make essential actions depend only on touch gestures; provide accessible controls and appropriate pointer/keyboard behavior.
- Keep loading, empty, unavailable and error states distinct. Do not present unimplemented or unread data as an empty server result, or a partial media scan as a complete profile archive.

## Verification and delivery

- Check the working tree before editing and preserve unrelated changes.
- For documentation-only changes, review consistency and `git diff --check`.
- Run the API checker, `swift test`, and builds for touched platforms when the SDKs are available. Add meaningful regression tests for changed behavior; avoid tests that merely mirror layout or implementation.
- Distinguish passing tests, successful compilation, simulator/device checks and live-server testing. Never claim checks that were not performed. Unsigned compilation does not validate Keychain behavior or distribution signing.
- Keep the README focused on the project, setup and actual capabilities; keep architecture and coverage documents focused on current behavior. Store personal paths, troubleshooting history and local working notes in ignored `LOCAL.md`. Never store secrets there either.
- Do not install toolchains, change global Xcode selection, alter signing identities/certificates or publish the app without a request. Standard local simulator signing is part of development verification.
- Summarize material findings, changes, checks and remaining limitations. Do not commit or push unless requested.
