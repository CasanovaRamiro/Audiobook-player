# Continue this project

Choose **System**, **Light**, or **Dark** from **Appearance** at the top left of the main library. The app defaults to **System** and remembers the selection across launches. [Appearance verification](verification.md#app-appearance-2026-12-12)

U4 is on main. The player shows a larger title, chapter context above the timeline, and a main row with Play/Pause and both 15-second skips. Use the secondary row for the 1- and 5-minute skips and the three-dot menu for book actions. The unsigned simulator compilation passed. The owner checks are pending. [U4 verification](verification.md#u4-player-layout-2026-12-11)

U3 is on main. Use **Favorite** and **Unfavorite** in the player's three-dot menu. Favorites appears above the ordinary root list and keeps its own drag order. Each shortcut opens the same book and listening position as its source row. The 27 core tests and unsigned simulator compilation passed. The owner checks are pending. [U3 verification](verification.md#u3-favorites-2026-12-11)

U2 is on main. Long-press a book and drop it onto a highlighted folder to move it there. Drop at an insertion line to reorder books or folders in their current location. VoiceOver offers **Move Up** and **Move Down** for reordering. Tap a book to open the player, then use its three-dot menu to rename the book or move it to another folder or the root. The unsigned simulator compilation passed. See [U2 verification](verification.md#u2-folder-drops-and-player-actions-2026-12-11) and [the UX plan](library-ux-plan.md) for the remaining owner checks.

U1 is on main. Catalog version 5 persists mixed book and folder order at every location. See [U1 verification](verification.md#u1-mixed-library-ordering-2026-12-11).

Grouped MP3 import (L7) is implemented on `codex/l7-mp3-chapters`, based on merged L6. From the library root, open **Import audiobook**, choose **MP3 Chapters**, and select at least two files. Review their order and enter a title. The player uses one timeline across the ordered chapters. See the [L7 verification record](verification.md#l7-grouped-mp3-chapters-2026-12-11) for checks and the pending iPhone journey.

Tap the pencil on a folder row to edit its name. Use **New Folder** inside a folder to create a child. See the [L6 verification record](verification.md#l6-folder-renaming-2026-12-11).

Single-file MP3 import, display-title renaming, and playback navigation are on main. See the verification records for [MP3 import](verification.md#l2-single-file-mp3-books-2026-12-11), [book renaming](verification.md#l1-book-renaming-2026-12-10-and-2026-12-11), and [playback navigation](verification.md#playback-navigation-2026-12-10).

## P1 checkpoint, 2026-12-10

The remaining sections record the original offline-player checkpoint on `feat/offline-player`.

### Goal and decisions

Build a personal offline iPhone player for the owner's existing M4B files. The owner approved Swift, SwiftUI, AVFoundation, MediaPlayer, and a local JSON catalog with copied audio files. No third-party runtime dependencies, backend, or store publication are required. Do not reconsider the stack without a new requirement.

Read `AGENTS.md` for the Pstack workflow, `docs/project-brief.md` for requirements, `docs/implementation-plan.md` for the approved sequence, and `docs/pstack-setup.md` for the pinned Pstack release and limitations.

### Current result

P1 is implemented. Five core behavior tests passed. Unsigned simulator and device builds passed with Xcode 27.2. Independent source review approved the interrupted-import recovery fix with no remaining blocking source findings.

The agent verified simulator import, playback, skip boundaries, copied-file independence, restoration after termination, and preservation across an in-place simulator update. The owner confirmed real M4B import, play and pause, both skips, continued playback while locked, and lock-screen controls on an iPhone 16 Pro running iOS 27.2.1. Keep these owner reports distinct from agent-observed results.

`docs/verification.md` contains exact commands and remaining checks. Synthetic screenshots and detailed local evidence are ignored under `.audit/evidence/`; they are not included in GitHub. The tracked verification guide preserves the result summary without depending on those local artifacts.

### Next steps

1. Check whether the owner has verified progress after swiping the app closed and reopening, and playback with airplane mode enabled. Do not count the earlier "Everything works" response as covering those additional checks.
2. Verify representative long-file import and playback responsiveness. Record measurements before setting performance thresholds.
3. Complete the remaining P1 checks and owner review before moving to P2 reliability work. P3 visual polish follows P2. Renaming, deletion, and visual direction still need product decisions.
4. Test a physical in-place signing refresh without uninstalling the app. Test after free provisioning expires when practical. Simulator update success does not prove either phone case.

### Setup and preservation

Full Xcode is at `/Applications/Xcode.app/Contents/Developer`. The signed app is installed on the owner's phone. Apple account sign-in, Mac signing authorization, and phone Developer Mode setup were completed. An Untrusted Developer prompt initially blocked opening; the owner subsequently reported successful playback.

Preserve bundle identifier `com.ramirocasanova.AudiobookPlayer` and the configured Personal Team. Refresh by installing over the existing app. Do not uninstall or change app identity to troubleshoot signing, because that can lose access to books and progress. Never commit private audiobooks, signing certificates, provisioning profiles, or account credentials.

No project-local verification skill has been generated. Use the tested commands and documented manual journey for now. Pstack remains pinned to v0.9.185, with OpenAI-only delegation and reduced panel diversity as documented in AGENTS.md.
