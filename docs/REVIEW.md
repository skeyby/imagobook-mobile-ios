# Initial prototype review

Reviewed on 16 December 2026 before the initial application commit. Scope: the agreed local, read-only photo client for iPhone, iPad and macOS.

## Result

No unresolved blocking findings for this prototype. One login-recovery defect was found and corrected before committing.

### Corrected: rejected OAuth registration was reused on every login attempt

If the authorization callback or token exchange reported `invalid_client`, the app retained the rejected public client ID. Retrying login reused that ID and could not obtain a new registration.

`AppStore` now removes the rejected instance's cached registration and explains that the user can try again. The next explicit attempt performs one fresh registration. Callback origin, path and state are validated first, and duplicate error parameters cannot trigger this invalidation. The previous error message is cleared when another login begins. No automatic registration or token-exchange retry was added.

A checked-in callback regression test covers valid state, rejected state and ambiguous errors. A separate isolated check exercised the actual `AppStore` with simulated browser, transport and Keychain implementations: rejection at either stage clears the old ID, saves no credentials, and the next explicit attempt registers once and succeeds.

## Reviewed areas

- OAuth callback validation, PKCE, per-instance registration and app identity; Keychain-only token persistence and serialized refresh/rotation.
- Authenticated API origin/path validation, redirect refusal, ephemeral transport, controlled OAuth errors and separation of media loading from API credentials.
- Personal timeline selection, server continuation preservation, client-side photo filtering, duplicate/repeated-cursor termination, cancellation and explicit error recovery.
- Full-width image sizing, content-warning gating, theme-aware spacing/borders and native carousel selection shared by swipes, arrows and counter.
- Xcode source references, deployment targets, signing defaults, public documentation, ignored local artifacts and the absence of personal paths or credentials in the commit contents.

## Verification

- API contract checker passes against the sibling OpenBook checkout and the recorded baseline.
- `swift test`: 22 tests pass in three suites, using fixtures and simulated transport.
- Release builds pass for generic iOS Simulator and generic macOS, with signing disabled. Debug builds and locally signed simulator execution were also exercised during development.
- The unchanged carousel source matches the version that passed two native simulator UI tests. Those tests cover horizontal swipes in both directions, arrow navigation, first/last boundaries, visible image and counter agreement, full width and natural proportions inside a vertical scrolling list. Both documented image dimensions and missing dimensions were tested.
- Additional temporary checks exercised automatic photo-feed pagination across three server pages and native Mac page-controller navigation/binding synchronization.
- Project references, documentation links and whitespace checks pass.

## Limits

The checked-in automated suite covers the core through SwiftPM; the Xcode scheme has no UI-test target. The focused UI and application-orchestration checks above used separate temporary fixture harnesses, rather than a checked-in UI suite.

This review did not repeat authentication against a live instance, exercise real Keychain failure modes on a physical device, or validate distribution signing. App artwork, distribution configuration and photo details/interactions remain outside the agreed prototype scope.
