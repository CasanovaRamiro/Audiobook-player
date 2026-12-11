# L1 catalog persistence probe

This reference records a storage-only comparison on 2026-12-10. The owner approved a synthetic 100-book fixture and a 250 ms rename budget with uninterrupted playback. The storage measurements below meet that budget for the synchronous catalog operation. They do not establish total UI latency or audible continuity.

## Fixture and timed work

The probe compiles the core sources with Swift 6 and `-O`. It runs in a command process on the same iPhone 16 Pro iOS 27.2 simulator as the live app checks. Both variants use the same generated 100-book, 19,091-byte JSON catalog. Each book declares 3,600 seconds of audio. No audio files exist in this storage fixture.

Accepted main `aa50f6d` has no rename operation, so its baseline is `saveProgress`. The feature variant uses `renameBook`. Both encode the full catalog and synchronously write it atomically. The timed region contains the actual mutation, encoding, and write. After each operation, the probe checks the exact decoded catalog and observable store against the expected result. Validation and fixture creation are outside the timed region.

Five alternating baseline/rename pairs each contain five warmups and 30 timed writes. All 175 writes per variant were verified with zero errors. The host reported 10 logical CPUs. Load averages before the simulator run were 6.32, 3.57, and 2.96. Alternating the variants reduces drift but does not remove host noise.

## Results

| Operation | Timed samples | Pooled median | Range |
| --- | --- | --- | --- |
| Accepted-main progress save | 150 | 0.7414 ms | 0.6564–2.6755 ms |
| L1 title rename | 150 | 0.7307 ms | 0.6623–1.2248 ms |

The ranges overlap. No relative speedup or regression verdict is claimed. The source performs JSON encoding and an atomic local file write; no profiler separated their costs. These results cannot identify the limiting operation or predict a larger catalog, device flash behavior, UI response, or playback gaps. The [raw output](evidence/l1/catalog-simulator.txt) includes every timed sample and verified write count.

The separate live fixture has 100 catalog entries, two original synthetic audio files, and 98 references to one one-hour tone M4B. It verifies that title changes preserve existing playback state. It is not the storage probe’s audio-free fixture. See [live observations and remaining acceptance](verification.md#live-simulator-check).

## Reproduce

Run from the L1 feature checkout at `4221097` with full Xcode selected and an iOS simulator booted. Set `simulator_id` to that simulator’s UUID. No app install or library-container change is performed by these commands.

```sh
simulator_id=4B90EB67-59AE-4B37-BB2A-8142C700B114
probe_dir=$(mktemp -d /private/tmp/l1-probe.XXXXXX)
mkdir -p "$probe_dir/accepted"
git show aa50f6d:Sources/AudiobookCore/Book.swift > "$probe_dir/accepted/Book.swift"
git show aa50f6d:Sources/AudiobookCore/LibraryStore.swift > "$probe_dir/accepted/LibraryStore.swift"
simulator_sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -O -swift-version 6 -parse-as-library \
  -sdk "$simulator_sdk" -target arm64-apple-ios17.0-simulator \
  "$probe_dir/accepted/Book.swift" "$probe_dir/accepted/LibraryStore.swift" \
  scripts/verify-l1-catalog.swift -o "$probe_dir/baseline"
xcrun --sdk iphonesimulator swiftc -O -swift-version 6 -parse-as-library -D RENAME \
  -sdk "$simulator_sdk" -target arm64-apple-ios17.0-simulator \
  Sources/AudiobookCore/Book.swift Sources/AudiobookCore/LibraryStore.swift \
  scripts/verify-l1-catalog.swift -o "$probe_dir/rename"
for run in 1 2 3 4 5; do
  xcrun simctl spawn "$simulator_id" "$probe_dir/baseline"
  xcrun simctl spawn "$simulator_id" "$probe_dir/rename"
done
```

This uses the existing framework toolchain and installs no application dependencies. Run it with local file-coordination and simulator access. A failed assertion or command invalidates the measurement.
