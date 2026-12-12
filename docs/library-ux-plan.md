# Library and player UX plan

Status: U1 implemented with freely mixed ordering. U2–U4 remain pending product choices. Continue the owner's one-feature-per-PR workflow after L1 through L7. Preserve current M4B, individual MP3, grouped MP3, folder, and rename behavior.

## Baseline and delivery

The owner reports all prior features complete. Local `origin/main` points to the L7 merge, `054cd44`. The original planning checkout remains on `codex/feature-2-playback-navigation` with existing documentation changes. U1 uses its own `codex/u1-library-order` worktree and draft PR. Start each implementation in its own `codex/` branch from current accepted main, using the project worktree workflow.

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
- Favorites appear at the top of the main library.
- The player needs a better layout for the one-minute and five-minute jumps.

Pending:

- Resolved for U1: books and folders can be freely interleaved at every location.
- Whether a favorite stays in its folder and also appears as a shortcut. Recommend a shortcut to the same book and progress.
- Which player control layout to use. Recommend prominent play/pause and fifteen-second skips, with longer skips visually secondary.
- Whether the folder-exit action goes to the root or the immediate parent. Recommend an explicit "Move to Library Root" action initially.
- Whether dragging folders into other folders belongs in U2. Reordering sibling folders is already included in U1.

Proposed defaults, not confirmed requirements:

- New books and folders append to their destination's saved order.
- Moving to a folder appends the book there; dropping between rows changes order without changing membership.
- Favorites can be ordered independently of their source location. Favoriting appends to Favorites. Unfavoriting preserves the source location and its order.
- Keep a root-level favorite in the main list as well as Favorites, so favoriting does not change its placement. Decide whether the owner prefers hiding this duplicate presentation.
- Consolidate rename, favorite, and folder-exit commands in a three-dot menu. Keep an accessible move alternative for users who cannot drag.
- A cancelled drag changes nothing. Reject external or stale drag payloads. Persist changes only after a valid completed drop.

## Verification policy

Current `AGENTS.md` overrides older plans and generic Pstack checklists. For U1 through U3, run existing core tests once and one simulator compilation because both core and app change. For U4, run one simulator compilation if only app presentation changes. Expand only for a new change or an observed failure. Do not add routine device builds, benchmarks, profiling, screenshots, computer use, or review agents.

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

- [ ] Dependency: U1 accepted. Settle folder-exit destination and whether folder reparenting is included.
- [ ] Files: `AudiobookPlayer/LibraryView.swift`, core store/catalog as required for folder reparenting, and verification notes.
- [ ] Drop a book onto a folder to move it there. Provide a visible destination highlight distinct from a reorder insertion marker. Support empty folders.
- [ ] Replace the separate row rename and move buttons with three-dot actions. Preserve renaming and provide the agreed explicit action for taking a book out of a folder.
- [ ] If folder reparenting is approved, preserve the folder subtree and its internal order. Reject moving a folder into itself or any descendant.
- [ ] A cancelled or invalid drop leaves membership and order unchanged. Moving affects catalog metadata, not audio files or progress.
- [ ] Run existing core tests once if core changes, plus one simulator build. Do not run core tests solely for app presentation changes.
- [ ] Owner journey, unverified by default: drag into an empty folder and a populated folder; reorder beside a folder without accidentally entering it; use three dots to move back out; relaunch.
- [ ] Finish with a draft PR for U2, including manual acceptance still pending.

## U3: Favorites at the top

- [ ] Dependency: U1 and U2 integrated. Settle shortcut behavior, root duplicates, and Favorites ordering.
- [ ] Files: core book/catalog/store, `AudiobookPlayer/LibraryView.swift`, player presentation only if favoriting is exposed there, and verification notes.
- [ ] Persist favorite status and show Favorites before the ordinary root contents. Show favorite books from nested folders in the main Favorites section.
- [ ] Add favorite and unfavorite actions through three dots. Open the same book ID and listening position from Favorites and its source folder.
- [ ] Apply the agreed duplicate-display and ordering rules. Favorites presentation must not silently move audio or reset folder membership.
- [ ] Run existing core tests once and one simulator build.
- [ ] Owner journey, unverified by default: favorite a nested book, open it at the top of the main library, confirm shared progress, relaunch, unfavorite, and confirm source placement remains intact.
- [ ] Finish with a draft PR for U3, including manual acceptance still pending.

## U4: Player layout

- [ ] Settle the player control arrangement before changing the UI.
- [ ] Files: `AudiobookPlayer/PlayerView.swift`, related presentation files if needed, and verification notes. Keep playback semantics and system skips intact unless explicitly approved otherwise.
- [ ] Improve title/chapter hierarchy, timeline spacing, and playback control prominence. Arrange longer skips according to the chosen design.
- [ ] Keep chapter context, loading and error states, readable elapsed and total times, and accessible labels and touch targets. Retain one-minute and five-minute jumps in the chosen arrangement.
- [ ] Run one simulator build for presentation-only work. Run existing core tests only if implementation also changes core logic.
- [ ] Owner journey, unverified by default: open single-file and grouped books, inspect long titles and larger text, scrub, and use every jump while paused and playing.
- [ ] Finish with a draft PR for U4, including manual acceptance still pending.
