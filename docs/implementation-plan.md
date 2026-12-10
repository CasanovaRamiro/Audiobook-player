# Initial implementation proposal

Status: approved by the owner on 2026-12-10. Application creation and initial implementation are authorized. Physical-device checks remain required before declaring P1 complete.

## Outcome and delivery order

Build an offline iPhone audiobook library and player. Import an existing M4B from Files, listen with 15-second skips, resume saved progress, and use playback controls while the phone is locked.

Planned delivery units are P1, P2, and P3, in that order. These are planning identifiers, not existing GitHub pull requests. P2 depends on P1. P3 depends on P2. Each branches from its accepted predecessor. Review each visible interaction with the owner before merging or moving to the next unit. No deployment or automatic merge is proposed.

## Technology comparison

| Option | Fit | Cost for this project |
| --- | --- | --- |
| Swift and SwiftUI with Apple playback APIs | Direct access to iPhone file import, audio sessions, and system media controls. Recommended. | Learn and maintain Swift. Full Xcode and personal-device signing are needed. Android would require separate work. |
| React Native and Expo with TypeScript | Viable, especially if Android or React reuse becomes a requirement. Expo Audio supports background playback and lock-screen controls. | Adds JavaScript packages and a native build layer without a current cross-platform requirement. Use pnpm if selected. |

Recommendation: Swift, SwiftUI, AVFoundation, and MediaPlayer. Use a standard Xcode project and Apple's test tools. Pin the selected Xcode and deployment target after inspecting available Xcode and the phone's iOS version. Start with no third-party runtime dependencies. No backend, hosting, login, cloud sync, or paid service is proposed.

Sources checked on 2026-12-10: [SwiftUI](https://developer.apple.com/documentation/swiftui), [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer), [audio sessions and background playback](https://developer.apple.com/documentation/avfoundation/configuring-your-app-for-media-playback), [remote commands](https://developer.apple.com/documentation/mediaplayer/mpremotecommandcenter), and [Expo Audio](https://docs.expo.dev/versions/latest/sdk/audio/). Actual M4B compatibility remains a device-test question.

## Proposed architecture

One app, with library and player views. Copy imported files into persistent app storage, independent of the original. Keep the original untouched. Store a book ID, display title, relative audio path, saved position, duration when known, and last-played time.

Compare two storage shapes: a local JSON catalog with atomic writes, or a SwiftData model with a database-backed persistence layer. Recommend JSON for the initial small library. It needs no database configuration and supports the current list-and-resume access pattern. Revisit if the product adds complex queries or relationships.

The library store owns file import and durable metadata. One playback controller owns AVPlayer, the active book, audio-session configuration, and system controls. Views observe these owners and send actions. Do not keep independent copies of playback position in separate screens. Save progress periodically and on pause or lifecycle changes. Never rely solely on an app-exit callback. Persist relative paths so updates do not depend on an old container's absolute path.

## P1: first end-to-end slice

- [ ] Dependency: owner approves this proposal; full Xcode is available; the device's iOS version and Apple signing team are confirmed.
- [ ] Files: proposed `AudiobookPlayer.xcodeproj`, `AudiobookPlayer/` app entry, library model and store, playback controller, library and player views, audio configuration, focused `AudiobookPlayerTests/`, project verification guide, and AGENTS.md command updates. Exact paths are fixed when the project is created.
- [ ] Change: import one supported real M4B, show it in a minimal library, play and pause, skip 15 seconds both ways, save progress, and resume after reopening. Include background playback and system lock-screen controls in this slice.
- [ ] Unit checks: seek clamping, catalog round-trip, failed-import cleanup, and progress restoration. Assert observable results, not internal call sequences.
- [ ] Live check: on the owner's iPhone, import from Files, play, pause, skip, lock the phone, use system controls, reopen, and verify saved progress. Test offline and after explicit termination. Do not promise audio continues after the user explicitly terminates the app.
- [ ] Performance check: use a representative long book. Establish first-build import and playback-start timings and observe peak memory with Xcode tools. Fail for crashes, full-file buffering, or a UI freeze during import. Agree numeric regression thresholds after measuring the first build; no trunk app baseline exists yet.
- [ ] Evidence: save commands, test outcomes, and UI evidence. Record any physical-device checks that require the owner. Owner reviews the working slice before P2.

## P2: everyday reliability and installation refresh

- [ ] Dependency: P1 passes and the owner accepts its interactions.
- [ ] Files: library store, playback controller, affected views, relevant tests, verification guide, and signing/refresh instructions.
- [ ] Change: handle interruption and audio-route changes, failed imports, missing files, and safe in-place development updates. Preserve library and progress with a stable app identity and signing team.
- [ ] Unit checks: exercise accepted error and persistence behavior introduced by this unit.
- [ ] Live check: listen, pause, disconnect headphones, resume, relaunch, and install a refreshed build over the existing app. The imported book and known saved position must remain. Test after provisioning expiry when it occurs; ordinary update success is not proof of the expiry case.
- [ ] Performance check: repeat P1 probes with the same book and device. Compare against its recorded baseline and investigate regressions before acceptance.
- [ ] Evidence: document the weekly refresh procedure without uninstalling the app. Owner reviews behavior before P3.

## P3: visual polish and optional library controls

- [ ] Dependency: P2 passes; owner chooses the visual direction and whether renaming and deletion belong in this unit.
- [ ] Files: library and player views, assets, optional library mutations, relevant tests, verification guide, and portfolio README.
- [ ] Change: refine typography, layout, artwork presentation, accessibility, and empty/error states. Add renaming and deletion only if approved. Proposed deletion removes only the app's copy.
- [ ] Unit checks: cover optional library mutations if added.
- [ ] Live check: inspect and drive the chosen design on the iPhone, including larger text, dark appearance, and player controls. Confirm original source files survive optional deletion.
- [ ] Performance check: repeat playback and import probes against P2. Inspect visible responsiveness after artwork and animation changes.
- [ ] Evidence: owner reviews final interactions and visuals; capture portfolio screenshots without including private audiobook files in Git.

## Repeatable verification

After project creation, establish a shared Xcode scheme and record tested `xcodebuild` build and test commands with an available simulator destination in AGENTS.md. Do not publish guessed commands as verified. Add a Pstack project verification skill when the real application and its driver exist. Simulator automation checks what it can; physical-device playback, lock-screen behavior, signing, and weekly refresh preservation require separate iPhone evidence. The current computer selects Command Line Tools rather than full Xcode, so no app build, test, or sample-file check has run.

## Approval and open checks

The owner approved the recommended native stack, local file/catalog storage, and P1 through P3 delivery plan on 2026-12-10. The owner reports iOS 27.2 on the iPhone 16. Confirm compatible Xcode and SDK availability before selecting deployment settings. Actual M4B compatibility, background media controls, persistence tolerance, import performance, and refresh preservation remain unproven. Use a five-second periodic progress save as the initial policy, plus saves on pause and lifecycle changes. Verify actual restore behavior before claiming a maximum-loss guarantee.
