# Library and player UX plan

U1 and U2 are on main. U3 is implemented for owner review. U4 still needs a player layout choice. Keep one draft PR per feature and preserve single-file and grouped audiobook behavior.

## Baseline and delivery

U2 started from the U1 merge, `4fe70de`. U3 started from the U2 merge, `17da06e`. Start each implementation in its own `codex/` branch from accepted main, using the project worktree workflow.

| Order | ID | One PR delivers | Dependency |
| --- | --- | --- | --- |
| 1 | U1 | Drag to reorder books and folders, with durable order | Accepted L7 baseline |
| 2 | U2 | Drag books into folders and consolidate actions into three dots | U1 |
| 3 | U3 | Favorites first in the main library | U1 and U2 integrated |
| 4 | U4 | Redesigned player and skip-control layout | Accepted L7 baseline; execute after U3 for sequential delivery |

This applies Pstack's Sequence work into verifiable units principle. Each PR includes its visible interaction and necessary persistence changes. There is no standalone catalog infrastructure PR. Implementation starts after the product choices are settled and the owner asks to proceed.

## Product choices

Confirmed:

- Drag and drop should replace the menu-heavy organization journey.
- Books and folders can change display position, and their chosen order survives relaunch.
- For U2, drop a book onto a folder to move it there. Find book actions in the player's three-dot menu, including **Move to Library Root** for books in folders.
- Favorites appear first on the main library screen. Each shortcut opens the same book and listening position as its source row, including in nested folders.
- Use **Favorite** or **Unfavorite** in the player's three-dot menu. Favoriting appends the shortcut. Drag Favorites into an independent saved order. Unfavoriting removes the shortcut and preserves the source row and its position.
- The player needs a better layout for the one-minute and five-minute jumps.

Pending:

- Resolved for U1: books and folders can be freely interleaved at every location.
- Which player control layout to use. Recommend prominent play/pause and fifteen-second skips, with longer skips visually secondary.

Assumptions and proposed defaults:

- New books and folders append to their destination's saved order.
- Moving to a folder appends the book there; dropping between rows changes order without changing membership.
- A root-level favorite also appears in its ordinary root position.
- A cancelled drag changes nothing. Reject external or stale drag payloads. Persist changes only after a valid completed drop.

## Verification policy

Follow the minimal verification policy in `AGENTS.md`. For U2, one simulator compilation covers the app source changes.

Leave UI journeys, drag feel, audio continuity, and phone acceptance to the owner. List them as unverified in each draft PR. They do not block draft PR creation. Preserve IDs, audio paths, chapter order, saved progress, and app identity through catalog changes. A library presentation order must never reorder MP3 chapters.

## U1: Drag to reorder with saved positions

- [x] Confirmed freely mixed ordering at root and in every folder.
- [ ] Files: `Sources/AudiobookCore/LibraryCatalog.swift`, `Book.swift` if needed, `LibraryStore.swift`, `AudiobookPlayer/LibraryView.swift`, and verification notes.
- [x] Add durable order for root and each folder, with backward-compatible decoding that preserves existing display order on first upgrade.
- [x] Long-press and drag an item to another position within its current location. Distinguish insertion targets from folder destinations, which U2 adds.
- [x] Keep rename, playback progress writes, and app relaunch from changing the saved order. Failed persistence must leave the previous durable order usable.
- [x] Run existing core tests once and one simulator build. Report the actual results.
- [ ] Owner journey, unverified by default: reorder several books and folders at root and inside a subfolder; relaunch and confirm the same order. Open and play a grouped book without changing chapter order.
- [ ] Finish with a draft PR for U1, including manual acceptance still pending.

## U2: Drag into folders and simplify row actions

- [x] Start from merged U1. Keep folders within their current parent.
- [x] Highlight the folder body when a book can move there, including empty folders. Use an insertion line when reordering.
- [x] Put book rename and move actions in the player menu. Keep folder rename on the folder row.
- [x] Save only after a valid drop. Use the existing store operations for membership and mixed order.
- [x] Run one simulator compilation. See [U2 verification](verification.md#u2-folder-drops-and-player-actions-2026-12-11).
- [ ] Owner journey, unverified by default: drag into an empty folder and a populated folder; reorder beside a folder without accidentally entering it; use three dots to move back out; relaunch.
- [ ] Finish with a draft PR for U2, including manual acceptance still pending.

## U3 Favorites at the top

- [x] Start from merged U1 and U2.
- [x] Save favorite book IDs in their own order in the catalog. Show Favorites above the ordinary root contents, including shortcuts to books in nested folders.
- [x] Add **Favorite** and **Unfavorite** to the player's three-dot menu. Open the same book and listening position from the shortcut and the source row.
- [x] Reorder Favorites independently by dragging between shortcuts or using VoiceOver's **Move Up** and **Move Down** actions. Keep a root favorite in its ordinary root position.
- [x] Run the core tests and one simulator build. [U3 verification](verification.md#u3-favorites-2026-12-11)
- [ ] Owner journey, unverified by default. Favorite a nested and a root book, reorder their shortcuts, and relaunch. Confirm shared progress and preserved source placement after unfavoriting. [U3 verification](verification.md#u3-favorites-2026-12-11)
- [ ] Finish with a draft PR for U3, including manual acceptance still pending.

## U4: Player layout

- [ ] Settle the player control arrangement before changing the UI.
- [ ] Files: `AudiobookPlayer/PlayerView.swift`, related presentation files if needed, and verification notes. Keep playback semantics and system skips intact unless explicitly approved otherwise.
- [ ] Improve title/chapter hierarchy, timeline spacing, and playback control prominence. Arrange longer skips according to the chosen design.
- [ ] Keep chapter context, loading and error states, readable elapsed and total times, and accessible labels and touch targets. Retain one-minute and five-minute jumps in the chosen arrangement.
- [ ] Run one simulator build for presentation-only work. Run existing core tests only if implementation also changes core logic.
- [ ] Owner journey, unverified by default: open single-file and grouped books, inspect long titles and larger text, scrub, and use every jump while paused and playing.
- [ ] Finish with a draft PR for U4, including manual acceptance still pending.
