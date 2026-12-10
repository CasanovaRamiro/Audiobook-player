# Verify Audiobook Player

## Playback navigation, 2026-12-10

The feature branch `codex/feature-2-playback-navigation` adds in-app tap and drag seeking, a time preview during dragging, and backward and forward 1-minute and 5-minute buttons. Existing 15-second buttons and system remote commands remain unchanged.

All five core tests passed. Unsigned simulator and device builds passed using the commands below. Both final builds include the fixed global gesture coordinates. Project and plist lint passed. Independent source review approved the revised gesture handling.

Agent-observed simulator checks used synthetic ten-hour and 45-second M4B files. The ten-hour fixture was generated with the following command and staged directly in the test simulator's catalog. This run does not verify long-file import performance.

```sh
ffmpeg -hide_banner -loglevel error -f lavfi -i anullsrc=r=8000:cl=mono \
  -t 36000 -c:a aac -b:a 8k -movflags +faststart /private/tmp/navigation-ten-hours.m4b
```

- Tapping the ten-hour midpoint reached 5:00:00.
- Horizontal dragging reached about 7:30 and 2:30 in the initial feature build.
- All six skip buttons moved by their labeled intervals around the midpoint.
- In the final simulator build, a five-minute jump and midpoint tap preserved playing state. Time continued advancing afterward. Pause worked afterward.
- Paused seeks stayed paused. Termination, an in-place simulator update, and reopening restored the saved five-hour position.
- In the final simulator build, five-minute skips clamped to 0:00 and 0:45. A one-minute forward skip clamped to 0:45.
- Accessibility exposes the timeline as an adjustable listening-position control with a spoken elapsed and total time. VoiceOver interaction and larger-text layout still need live checks.

The initial gesture captured vertical swipes starting on the timeline and sought accidentally. The fix permits simultaneous scrolling, rejects predominantly vertical gestures, and measures displacement in global coordinates. Source review approved it. The UI tool subsequently failed coordinate input with `noWindowsAvailable` and screen-capture errors. Final horizontal-drag and vertical-scroll regression checks remain pending. A vertical excursion that returns within the tap tolerance before release can still count as a tap; this is a known minor interaction edge.

Before merging, verify tap, horizontal drag, vertical scrolling from the timeline, and time preview on the iPhone. Test 15-second, 1-minute, and 5-minute skips at both ends. Confirm lock-screen controls still offer their existing 15-second skips. No physical-device acceptance of this feature is claimed.

## Current checkpoint

On 2026-12-10, the parent independently ran all five core behavior tests successfully after the interrupted-import recovery fix. Independent source review approved the fix with no remaining blocking source findings. Project and plist lint, scheme XML, and Swift syntax checks passed.

The owner explicitly authorized acceptance of the Xcode and Apple SDKs agreement on 2026-12-10. Xcode setup now passes `xcodebuild -license check` and `xcodebuild -checkFirstLaunchStatus`. Xcode 27.2 build 27B52 is installed and selected, with iOS 27.2 and simulator SDKs available.

The regular SwiftPM command below passed all five tests. Both unsigned iPhone and simulator builds passed. The iOS 27.2 simulator runtime is installed. Simulator interaction checks and a signed installation on the owner's iPhone 16 Pro running iOS 27.2.1 succeeded.

The owner confirmed that importing an M4B, play and pause, both 15-second skips, continued playback while locked, and lock-screen controls work on the iPhone. These are owner-reported acceptance results. Airplane-mode playback, restoration after termination on the phone, representative long-file behavior, and physical refresh preservation remain separate pending checks.

## Simulator journey results

The agent drove the app in Device Hub with a synthetic 45-second M4B. Import through Files, play and pause, both skips, and clamping at both ends passed. Playback continued after removal of the staged source file. Force termination and reopening restored the saved position.

Installing a simulator build with bundle version 2 over the existing app preserved the catalog, copied audio bytes, and saved position. This proves an ordinary simulator update preserves this fixture. It does not establish physical-device refresh or provisioning-expiry behavior.

Local evidence is saved under `.audit/evidence/first-slice-verification.json` and `.audit/evidence/simulator-after-update.png`. These ignored artifacts contain the synthetic fixture's results.

## Core tests

With full Xcode selected, run:

```sh
swift test --disable-sandbox --scratch-path .build/xcode
```

This passed all five Swift Testing tests on 2026-12-10. The preceding XCTest compatibility summary reports zero XCTest tests; the following Swift Testing result reports the five tests actually executed. Core tests belong to this Swift package; the app scheme has no test target. App build, core tests, and user-journey checks are separate commands and evidence.

The earlier Command Line Tools have incompatible SwiftPM manifest components. The direct compiler fallback below remains a diagnostic alternative; full Xcode is the normal verification route.

Five Swift Testing tests passed on macOS with the Command Line Tools using the compiler runner below. Run these commands in a regular terminal so `NSFileCoordinator` can access local fixtures.

```sh
(
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
mkdir -p .build/direct
xcrun swiftc -swift-version 6 -parse-as-library -emit-library -emit-module \
  -module-name AudiobookCore Sources/AudiobookCore/*.swift \
  -o .build/direct/libAudiobookCore.dylib \
  -emit-module-path .build/direct/AudiobookCore.swiftmodule \
  -module-cache-path .build/direct/ModuleCache
cat > .build/direct/Runner.swift <<'EOF'
import Testing

@main
struct Runner {
    static func main() async {
        let _: Never = await Testing.__swiftPMEntryPoint()
    }
}
EOF
CLT_FRAMEWORKS="$DEVELOPER_DIR/Library/Developer/Frameworks"
xcrun swiftc -swift-version 6 -module-name AudiobookCoreTests \
  -module-cache-path .build/direct/ModuleCache \
  -plugin-path "$DEVELOPER_DIR/usr/lib/swift/host/plugins/testing" \
  -F "$CLT_FRAMEWORKS" -I .build/direct -L .build/direct -lAudiobookCore \
  -Xlinker -rpath -Xlinker "$PWD/.build/direct" \
  -Xlinker -rpath -Xlinker "$CLT_FRAMEWORKS" \
  Tests/AudiobookCoreTests/*.swift .build/direct/Runner.swift \
  -o .build/direct/AudiobookCoreTests
DYLD_LIBRARY_PATH="$DEVELOPER_DIR/Library/Developer/usr/lib" .build/direct/AudiobookCoreTests
)
```

A separate macOS probe imported a synthetic AAC M4B through `AudioImport` and `LibraryStore`, compared the local copy with the source, and reopened at a saved position. The fixture and probe live outside tracked files.

## iOS build

The following unsigned simulator build passed with full Xcode 27.2. A simulator runtime is needed to launch the app, but not for this compilation check.

```sh
xcodebuild -project AudiobookPlayer.xcodeproj -scheme AudiobookPlayer \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

The unsigned physical-iPhone build also passed:

```sh
xcodebuild -quiet -project AudiobookPlayer.xcodeproj -scheme AudiobookPlayer \
  -destination 'generic/platform=iOS' -derivedDataPath .build/device \
  CODE_SIGNING_ALLOWED=NO build
```

The installed SDK is not a simulator runtime. If `xcrun simctl list runtimes` has no available iOS runtime, install the matching one with:

```sh
xcodebuild -downloadPlatform iOS -buildVersion 27.2 -architectureVariant arm64
```

## iPhone acceptance

The signed app is installed. The owner completed the main playback journey on 2026-12-10. Use this checklist for subsequent verification; the checkpoint above distinguishes completed and pending checks.

1. Build and run the shared scheme on the iPhone. Select your Personal Team under **Signing & Capabilities**.
   If iOS reports **Untrusted Developer**, open **Settings → General → VPN & Device Management**, select your own Apple Development profile, and trust it. Keep internet access available for profile verification. This prompt appeared during setup; the owner subsequently confirmed playback works.
2. Import an M4B available in Files. Confirm the book appears and the original file stays in Files.
3. Open the book. Play, pause, and skip in both directions. Confirm skips stop at the book's start and end.
4. While playing, lock the iPhone. Confirm audio continues and use lock-screen play, pause, and both skip controls.
5. Pause at a known position. Terminate and reopen the app, then reopen the book. Confirm it restores the saved position.
6. Turn on airplane mode. Confirm the imported book plays, skips, and saves progress offline.
7. Repeat import with a representative long M4B. Observe UI responsiveness and peak memory in Xcode and record import and playback-start times.
8. Run a fresh build over the installed app with the same bundle identifier and signing team. Do not uninstall the app. Confirm the book and saved position survive. Repeat after the free provisioning period expires when practical.

Keep the stable bundle identifier `com.ramirocasanova.AudiobookPlayer` and the same Personal Team for weekly refreshes. If signing fails, diagnose it before changing identity or deleting the app. The refresh-preservation check is still pending on the real iPhone.

A project verification skill has not been generated yet. The simulator journey above has been exercised; the commands and acceptance checks in this document remain the current verification workflow.
