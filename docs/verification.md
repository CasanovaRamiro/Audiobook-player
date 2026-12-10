# Verify Audiobook Player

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
