# Verify Audiobook Player

## Current checkpoint

On 2026-12-10, the parent independently ran all five core behavior tests successfully after the interrupted-import recovery fix. Independent source review approved the fix with no remaining blocking source findings. Project and plist lint, scheme XML, and Swift syntax checks passed. These results do not establish iOS compilation or phone behavior.

Xcode 27.2 build 27B52 is installed and selected. `xcodebuild -version` succeeds, but SDK, build, and simulator commands are blocked by the unaccepted Xcode and Apple SDKs license agreement. The owner has been asked for explicit approval. No license has been accepted by the agent.

## Core tests

Run `swift test` from the repository in a terminal with full Xcode selected after license acceptance. This command is pending on the new Xcode installation. The installed Command Line Tools have incompatible SwiftPM manifest components. Core tests belong to this Swift package; the app scheme has no test target. App build, core tests, and user-journey checks are separate commands and evidence.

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

Select full Xcode with its iOS platform installed. The build is pending Xcode first-launch setup.

```sh
xcodebuild -project AudiobookPlayer.xcodeproj -scheme AudiobookPlayer \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

## iPhone acceptance

These checks are pending on the owner's iPhone.

1. Build and run the shared scheme on the iPhone. Select your Personal Team under **Signing & Capabilities**.
2. Import an M4B available in Files. Confirm the book appears and the original file stays in Files.
3. Open the book. Play, pause, and skip in both directions. Confirm skips stop at the book's start and end.
4. While playing, lock the iPhone. Confirm audio continues and use lock-screen play, pause, and both skip controls.
5. Pause at a known position. Terminate and reopen the app, then reopen the book. Confirm it restores the saved position.
6. Turn on airplane mode. Confirm the imported book plays, skips, and saves progress offline.
7. Repeat import with a representative long M4B. Observe UI responsiveness and peak memory in Xcode and record import and playback-start times.
8. Run a fresh build over the installed app with the same bundle identifier and signing team. Do not uninstall the app. Confirm the book and saved position survive. Repeat after the free provisioning period expires when practical.

Keep the stable bundle identifier `com.ramirocasanova.AudiobookPlayer` and the same Personal Team for weekly refreshes. If signing fails, diagnose it before changing identity or deleting the app. The refresh-preservation check is still pending on the real iPhone.

A project verification skill has not been generated yet. Its launch-and-drive instructions must first be proven against a running application. Complete Xcode setup and simulator launch before recording an executable UI driver.
