# Project brief

## Confirmed requirements

- Build a polished mobile audiobook player for the user's own iPhone 16. The sole initial user is the project owner.
- The connected device is an iPhone 16 Pro running iOS 27.2.1. Xcode 27.2 is installed and builds the app.
- Use the owner's existing M4B audiobook files. The owner confirmed successful import and playback of a real file on the iPhone.
- The owner already has the files on a computer and transfers them to the iPhone using AirDrop. Acquiring or downloading audiobooks is outside the app's scope.
- The files already play in an existing Apple app. The owner is unsure of its name, possibly iMovie, and finds its listening experience poor.
- Playback must work offline after import.
- Install on the owner's phone for personal use. App Store and Play Store publication are not required.
- Main journey: import an audiobook from the iPhone Files app, such as Downloads, listen, resume later, and delete it when no longer wanted.
- First version: import, play, pause, skip backward 15 seconds, skip forward 15 seconds, and remember each book's playback position across app reopening.
- Continue playback when the phone is locked or the app is in the background.
- Show system playback information and controls on the lock screen, like the user's Spotify example.
- The user wants a visually polished application and may feature it in a portfolio later.
- Book renaming and deletion are optional conveniences, not priorities for the first working slice.
- The owner does not have paid Apple Developer Program membership.
- Weekly connection to the Mac to refresh a free development installation is acceptable, provided imported books and listening progress are preserved.
- Preserve the library and per-book progress across normal in-place development-app refreshes. Verify this on the actual iPhone before treating the installation workflow as reliable.
- Start with requirements discovery and Pstack's engineering workflow.
- Obtain explicit approval of the initial technology choices and implementation plan before application creation.
- Deliver a minimal end-to-end working slice, then small verified increments.
- Use pnpm if JavaScript or TypeScript is selected.

## Assumptions

- Imported books remain available inside the app independently of the original file. This awaits confirmation.
- Cloud sync, accounts, online audiobook catalogs, and purchases are unnecessary for the first version. This awaits confirmation.

## Unresolved decisions

- The owner's imported M4B plays successfully on the iPhone. Broader codec, metadata, and protection compatibility remain untested. File acquisition needs no further investigation.
- Does "close the app" mean backgrounding, explicitly swiping it away, or both? Background playback and restoring progress after termination are separate acceptance checks.
- If deletion is added, does it remove only the app's copy? That behavior has been recommended but not explicitly confirmed.
- Visual direction after the first working slice.
- The initial stack and plan are approved below. Physical-device refresh preservation and airplane-mode acceptance remain unverified.

## Draft acceptance checks

These translate the user's description into observable checks. The approved implementation plan is in `docs/implementation-plan.md`; current results are in `docs/verification.md`.

- Import a supported sample M4B from Files and find it in the library.
- Play and pause the imported book.
- Skip 15 seconds in either direction, clamped to the book's beginning and end.
- Lock the phone during playback and hear uninterrupted audio. Use system play, pause, and skip controls.
- Leave and reopen the app and resume the same book near its saved position. Exact save frequency and tolerance remain undecided.
- Reopen after explicit termination and recover saved progress. Continued audio after explicit termination is not promised.
- After importing a locally available file, enable airplane mode and confirm playback, skips, and saved progress still work.
- Import a book and save a known listening position. Install a refreshed development build over the existing app with the same app identity and signing team, without uninstalling it. Verify the book and position remain available. Repeat after provisioning expiry when practical; ordinary update success alone does not prove the expiry scenario.
- Confirm deletion semantics before implementing the optional delete action.

## Approval record

The owner explicitly approved Swift, SwiftUI, Apple playback APIs, local file/catalog storage, and the working slice → reliability → visual polish sequence on 2026-12-10. See `docs/implementation-plan.md`. Application implementation is authorized. Device signing, physical installation, and verification depend on full Xcode and the owner's Apple account.
