# Project brief

## Confirmed requirements

- The current player progress bar shows the elapsed time and duration of the active chapter. A chapter transition resets the bar to the new chapter. Remove the book-wide chapter ticks.
- The primary player has five controls in order: previous chapter, back 15 seconds, play or pause, forward 15 seconds, and next chapter. The chapter list remains available for longer jumps.
- The iPhone lock screen shows the same chapter-relative progress.
- Listening History shows chapter names or numbers and chapter-relative positions. Adjacent listening sessions separated by a pause under two minutes can appear in the same block.

- Open the full book player from the home screen's Continue listening card, including its Chapters action. Show the current chapter number and total in Continue listening and in the player.

- When importing one MP3 from Files, default to **Complete book** and keep the standalone import behavior. **Chapter of a book** can start a grouped MP3 book or add to an existing grouped MP3 book.
- For an existing group, choose the chapter position and review the chapter order and saved progress before confirming. Apply the same placement and progress rules as **Add to Book**. Canceling or a failed import leaves the library unchanged.
- Keep the existing M4B and multiple-MP3 import flows. Use **Add to Book** for standalone MP3s already in the library.

- Show the audio time remaining in the player for the whole book and for the current chapter when its end is known. Support single-file chapter markers and grouped audio files. Update the estimates after seeks and chapter changes, and hide each estimate when its end is unknown.
- Show embedded covers in the library and player for existing and newly imported audiobooks. Covers work offline.
- Use the same book icon in both places when embedded artwork is missing or unreadable.

- Give the single-file Chapters list more room per chapter. Show the duration when the chapter end is known, and distinguish earlier, current, and upcoming chapters.

- In the Chapters list for a single-file audiobook, preview and copy a prompt that asks an external AI tool for chapter names, recording-specific start times, and sources. Include the known title, narrator, edition, and duration. Ask for unknown starts to be left blank.
- Paste and edit chapter suggestions offline. Apply only chapters with verified start times. Keep untimed chapters as drafts. Preserve existing markers unless the owner explicitly chooses to replace them.

- Keep recent listening history for each book across launches. Record playback starts, playback stops, sleep timer stops, and the position immediately before a major jump. Open **Listening History** from the player to see the current book's entries and select a position.
- A chapter or history selection is a major jump when it moves playback. A committed scrub or corresponding accessibility adjustment is a major jump when the actual movement after clamping is at least 30 seconds. Routine 15-second skips and automatic resume rewinds do not add jump entries.
- Offer **Undo Jump** directly in the player after a major jump. The pre-jump position stays in history after Undo expires. Selecting a history entry and using Undo are explicit seeks. They land at the selected position, clear the previous pause, and preserve the playing or paused state.

- Offer **End of chapter** in the sleep timer when the current chapter has a known end. Use saved or embedded single-file markers and grouped chapter file boundaries. Pause and save progress at the boundary. Fade out during the final five seconds, support locked playback, and clear the timer on app quit.
- Seeking or skipping with **End of chapter** active targets the destination chapter’s end. **Add 5 minutes** switches to a five-minute countdown from the tap.

- Resume five seconds before the position where playback paused, regardless of pause length. Clamp to the start of the current chapter when known, or the beginning of the book otherwise. Apply once per resume, including after sleep timer stops. Remove the Smart Rewind setting. The owner uses manual skips for longer rewinds. Explicit seeks and chapter jumps use the selected position.

- Show embedded M4B chapters and start with an empty list when no chapters are embedded. In a single-file book, mark the current position or enter a timestamp, then edit or delete any marker. Save edits in the app and preserve the audio file.
- Show a Chapters list with names and start times. A chapter jump preserves the current playing or paused state. Preserve grouped MP3 playback, chapter order, and saved positions.

- The owner wants to keep drag reordering and make dropping an item in the intended position easier.

- U1: freely interleave books and folders at the root and in every folder using drag reordering. Persist the order across launches and preserve existing books, folder membership, chapters, and progress.
- U2 moves books into folders by dragging onto the folder, including empty folders. The folder highlight distinguishes a move from reordering between rows.
- Tap a book row to open the player. Find **Rename**, **Move to Another Folder**, and **Move to Library Root** in the player's three-dot menu when applicable. Folder rows keep their rename action.
- Moving a book preserves its audio, chapter order, and listening progress, including while the book is playing.
- U3 shows Favorites above the ordinary book and folder list on the main library screen. Favorites are shortcuts to the same books and listening positions, including books in nested folders.
- Use **Favorite** and **Unfavorite** in the player's three-dot menu. Favoriting appends to Favorites. Drag Favorites into an independent order that survives relaunch. Unfavoriting removes the shortcut and preserves the book's source placement.
- The book title comes first, followed by the current chapter and its timeline.
- Retain listening progress, system controls, and applicable actions in the player's three-dot menu.
- Choose **System**, **Light**, or **Dark** for the app's appearance. The choice applies immediately and persists across launches. **System** follows the device appearance.
- Build a polished mobile audiobook player for the user's own iPhone 16. The sole initial user is the project owner.
- The connected device is an iPhone 16 Pro running iOS 27.2.1. Xcode 27.2 is installed and builds the app.
- Use the owner's existing M4B audiobook files. The owner confirmed successful import and playback of a real file on the iPhone.
- Import one playable, unprotected MP3 from Files as one audiobook.
- The owner already has the files on a computer and transfers them to the iPhone using AirDrop. Acquiring or downloading audiobooks is outside the app's scope.
- The files already play in an existing Apple app. The owner is unsure of its name, possibly iMovie, and finds its listening experience poor.
- Playback must work offline after import.
- Install on the owner's phone for personal use. App Store and Play Store publication are not required.
- Main journey: import an audiobook from the iPhone Files app, such as Downloads, listen, resume later, and delete it when no longer wanted.
- First version: import, play, pause, skip backward 15 seconds, skip forward 15 seconds, and remember each book's playback position across app reopening.
- In the player, tap or drag the current chapter timeline to seek within that chapter. System skip controls stay at 15 seconds.
- Continue playback when the phone is locked or the app is in the background.
- Show system playback information and controls on the lock screen, like the user's Spotify example.
- The user wants a visually polished application and may feature it in a portfolio later.
- L1 renames a book’s displayed title without renaming the audio file. Save trims surrounding whitespace and newlines, rejects blank titles, and allows duplicate book titles. Cancel discards the draft. The owner confirmed these rules on 2026-12-10.
- Deliver L1 in its own draft PR. Owner interaction review remains required before merge.
- For L1 performance verification, the owner approved a synthetic 100-book catalog and a 250 ms rename budget with uninterrupted playback. Core persistence timing and live playback observations are separate checks.
- Deletion remains outside L1.
- L3 adds named folders at the library root inside the app. The owner confirmed that Save trims surrounding whitespace and newlines and rejects blank names and compares folder names without case sensitivity when checking for duplicates.
- Create a folder, open it, and return to the library using Back.
- L4 moves a book from the library root into a folder, between folders, or back to the root. A book appears in one location. Cancel leaves its location alone. A move preserves its audio, ID, and saved progress across reopening.
- Deliver L4 in its own draft PR for owner review.
- L5 creates named subfolders and moves books into and out of them. Each folder shows its direct children and books. Use Back to return to its parent.
- The owner confirmed that L5 trims surrounding whitespace and newlines, rejects blank names, and compares sibling names without case sensitivity. Folders with different parents can share a name. The hierarchy has no fixed depth limit. The owner expects to use up to four levels.
- In L5, browse folders in the move picker and choose **Move Here** to commit. The picker also offers **Move to Library Root**. Cancel leaves the book in its current location.
- Deliver L5 in its own draft PR for owner review. Moving folders and importing inside a folder are separate features.
- L6 renames folders at the root and any depth using the pencil on the folder row. The form starts with the current name. Cancel discards the draft.
- Save trims surrounding whitespace and newlines, rejects blank names, and checks for duplicates among siblings without case sensitivity. Saving the same name, changing its capitalization, and reusing a name under a different parent are allowed.
- A renamed folder keeps its subfolders and books. Book audio and saved progress survive reopening. Deliver L6 in its own draft PR for owner review.
- L7 imports two or more MP3 files from Files as one audiobook at the library root. The owner confirmed natural filename order, manual reordering, and a required book title before import on 2026-12-11.
- Play grouped MP3 chapters in the chosen order and resume from the saved position in the book. Keep single-file MP3 and M4B import available. Deliver L7 in its own draft PR for owner review.
- The owner does not have paid Apple Developer Program membership.
- Weekly connection to the Mac to refresh a free development installation is acceptable, provided imported books and listening progress are preserved.
- Preserve the library and per-book progress across normal in-place development-app refreshes. Verify this on the actual iPhone before treating the installation workflow as reliable.
- Start with requirements discovery and Pstack's engineering workflow.
- Obtain explicit approval of the initial technology choices and implementation plan before application creation.
- Deliver a minimal end-to-end working slice, then small verified increments.
- Use pnpm if JavaScript or TypeScript is selected.

## Listening status and filters

- Show **Not Started**, **In Progress**, or **Finished** on each library book. A playback record or a positive saved position makes an unfinished book **In Progress**.
- Reaching the end of the whole book makes it **Finished**. A seek to the end or a sleep stop at an earlier chapter leaves it unfinished. Existing books saved at their known duration start as **Finished**.
- Use the book's three-dot menu to mark it finished or unfinished. Keep its saved position, folder placement, and manual order. Marking it unfinished restores the status indicated by its playback record and position.
- Share one filter across the library, Favorites, and all folder levels. Start in **All**. Keep folders visible and matching books in their saved order. Reorder in **All**.
- Continue listening remains independent of the filter. It chooses the most recently played book with a playback record whose status is unfinished.

## Add to Book requirements

- From the player’s three-dot menu, add a standalone MP3 to an existing grouped MP3 book. Choose any slot in the destination’s chapter order. The new chapter uses the standalone book’s title.
- Before confirming, review the resulting chapter order and both books’ saved positions before and after the move. The review discloses that the standalone entry and its favorite, metadata, custom markers, chapter drafts, and listening history will be removed.
- A previously played destination keeps its place in the existing audio. Its listening history moves with the existing audio. An append leaves the old end at the new chapter’s start.
- A destination that has never played inherits the standalone book’s position within the inserted chapter, along with its last-played and pause times.
- Pause the standalone book before adding it. Confirmation saves the chapter and removes the standalone entry together. Cancellation or a failed save keeps both books. A successful move opens the updated destination paused.

## Book metadata editing requirements

- Extend the player's existing title editor to support title, author, narrator, series, and description. Manual edits work offline and preserve book identity, audio, and listening progress.
- Preview the external metadata prompt before copying it. Parse and review the response offline, and let the owner choose which fields to apply.

## Assumptions

- Use the previous and next chapter starts as the chapter navigation targets. The respective control is unavailable when there is no adjacent chapter.
- Use the full-book timeline when a book has no chapter markers. A leading interval before the first marked chapter appears as an introduction.
- Keep the stored history events and group them for display. Major jumps and sleep timer stops remain visible. A short pause merges only when playback resumes within the same chapter and no major jump intervenes.

- Tapping the book in Continue listening opens it the same way as a library row. The separate **Resume** button still starts playback. The card uses the saved position, and the player uses the live position or scrub preview. Hide the chapter label when that position has no known chapter.

- A group started with one MP3 uses a title entered during import and appears at the library root, consistent with the multiple-MP3 flow.

- Place remaining time below the timeline labels and let the estimates stack when space is tight. Show the estimates for the preview position during scrubbing.

- Derive chapter status from the current playback position. Use Earlier for chapters whose end the position has passed or reached, Current for the chapter at the position, and Ahead for later chapters. Earlier describes position in the book.

- The metadata response is one JSON object. An omitted, null, or blank value appears as “No suggestion.” Filling an empty field starts selected. Replacing an entered value requires selecting it in the preview.
- Applying suggestions updates the current draft. Save writes it to the catalog. Clearing an optional field is a manual edit, and the title remains required.
- Chapter paste-back uses one `start | title | source` line per chapter. The start and source can be blank. The owner confirms each valid start after checking the recording or its source.
- Suggestions at the same parsed start time conflict. Repeated titles are allowed. In merge mode, an existing marker takes precedence at the same start time. Malformed rows and invalid times can be corrected or removed during review.
- Unapplied suggestions can be saved as drafts for the current book. Narrator and edition can be supplied for the prompt without editing the library record.

- Keep the 100 most recent listening history entries per book. Offer Undo for 10 seconds after the latest major jump in the current book.

- The chapter timer waits while playback is paused. It clears if a seek lands where no chapter end is known or if another book opens.

- Each book's pause time persists with its saved position, so the resume rewind also applies after switching books or reopening the app.

- The Chapters list shows markers in start-time order. Times can be entered as seconds, minutes and seconds, or hours, minutes, and seconds.

- On iOS 27, use native SwiftUI reordering so neighboring rows move aside and a placeholder previews the drop position. Save order only when the drag completes. Keep the existing interaction on older supported iOS releases. The owner requested live movement of surrounding items; the resulting drag feel awaits owner interaction acceptance.

- U1: new books/folders and books moved to a destination append to its order. Upgrade retains the previous folders-first display until manually reordered.
- U2 keeps folders in their current parent. Drag a folder between rows to reorder it alongside its siblings.
- U3 also shows a root-level favorite in its ordinary root position so favoriting preserves the main library order.
- U4 lets the longer skips wrap into two rows when space or text size requires it.
- New installations default to **System**. The **Appearance** menu sits at the top left of the main library and stays available when the library is empty or unavailable.
- Imported books remain available inside the app independently of the original file. This awaits confirmation.
- Cloud sync, accounts, online audiobook catalogs, and purchases are unnecessary for the first version. This awaits confirmation.
- The player previews the time while dragging and seeks on release. The timeline is available when the audiobook has a known duration.
- L3 lists folders in creation order, before books.
- In L4, tapping a destination commits the move. The picker marks the current location and lists the root first, then folders in creation order.

## Unresolved decisions

- Owner acceptance of the new player, history readability, and iPhone lock-screen progress awaits physical-device testing.

- Confirm the draft rule for grouped audiobook covers. The app proposes using the first readable cover in playback order.
- The owner's imported M4B plays successfully on the iPhone. Broader codec, metadata, and protection compatibility remain untested. File acquisition needs no further investigation.
- Does "close the app" mean backgrounding, explicitly swiping it away, or both? Background playback and restoring progress after termination are separate acceptance checks.
- If deletion is added, does it remove only the app's copy? That behavior has been recommended but not explicitly confirmed.
- Visual direction after the first working slice.
- The initial stack and plan are approved below. Physical-device refresh preservation and airplane-mode acceptance remain unverified.

## Draft acceptance checks

- Play a book with short and long chapters. Confirm the progress bar shows elapsed and total time within each chapter and resets at transitions. Scrub within a chapter and use all five controls while paused and playing.
- Play across chapter boundaries while the phone is locked. Check that the lock-screen title, elapsed time, and duration update for the new chapter. Try system 15-second controls and scrubbing.
- Pause and resume within the same chapter in under two minutes, then pause for two minutes or longer. Open Listening History and confirm these appear as one block and separate blocks respectively. Check a chapter crossing, a major jump, a sleep timer stop, and history jump targets.

These translate the user's description into observable checks. The approved implementation plan is in `docs/implementation-plan.md`; current results are in `docs/verification.md`.

- Open Chapters partway through an M4B. Check that long titles have room to wrap and rows show readable durations and start times. Check that the current chapter stands out, earlier chapters have checkmarks, and upcoming chapters are visibly distinct. Jump to an earlier chapter, reopen the list, and confirm the indicators follow the new position.

- Open a single-file M4B or MP3, preview and copy its chapter prompt, then paste a response while offline. Review the source and edit a suggestion. Verify a start time and confirm it appears in the Chapters list after applying. Open that chapter and check its progress bar.
- Paste a blank start, a malformed line, a time beyond the book, and a start matching an embedded or manually saved marker. Confirm merge keeps the existing markers. Reopen the book and confirm the unapplied suggestions are still available.
- Choose to replace an existing list, cancel at the confirmation, then retry and confirm. Check that the resulting list contains the verified suggestions and that playback and saved position behave as before.

- Play and pause a book, then let a sleep timer stop active playback. Open **Listening History** and check that the newest entries show their positions, date and time, and reasons. Check that a different book has its own entries and that entries survive reopening the app.
- Use a major jump and immediately select **Undo Jump**. Let Undo expire after another jump, then return to the pre-jump position from history. Check that 15-second skips and scrubs clamped to less than 30 seconds leave no jump entries. Select a history entry while paused, then play from that exact position.
- Pause and resume after short and long pauses. Confirm playback starts five seconds before the paused position, or at the current chapter start if closer. Repeat with the lock-screen controls and Continue listening after reopening the app. Check an exact chapter start and a book without chapters.

- Import a supported sample M4B from Files and find it in the library.
- Play and pause the imported book.
- Skip 15 seconds in either direction, clamped to the book's beginning and end.
- Tap the midpoint of a three-minute chapter and confirm playback moves to about one minute and thirty seconds into that chapter. Drag in either direction and confirm the elapsed time follows the drag, then confirm the seek lands on release.
- Jump 15 seconds and navigate between adjacent chapters in each direction. Confirm skips stop at the book's beginning and end and chapter navigation disables unavailable directions. Confirm a paused book stays paused, a playing book keeps playing after a seek within the book, and reopening restores the saved position.
- Open a single-file book and a grouped book. Check that long book and chapter titles wrap at larger text sizes, elapsed and total time remain visible, and the controls remain reachable. In the grouped book, navigate across chapters and confirm the chapter number, title, and progress bar follow the resulting position.
- Open **Appearance** in the main library. Choose **Light** and **Dark** and confirm the library, player, and app sheets use the selected appearance. Relaunch with an explicit choice, then switch to **System** and change the device appearance.
- Lock the phone during playback and hear uninterrupted audio. Use system play, pause, and skip controls.
- Leave and reopen the app and resume the same book near its saved position. Exact save frequency and tolerance remain undecided.
- Reopen after explicit termination and recover saved progress. Continued audio after explicit termination is not promised.
- Move a book from the root into one folder, then another, then back to the root. Confirm it appears only at its destination, cancel leaves it where it was, and its location and progress survive reopening. Try moving the currently playing book and check that playback continues.
- Drag a book into an empty folder, then drag another beside a populated folder. Check the folder highlight and insertion line, and cancel a drag to check that it saves no change. Use the player's three-dot menu to move a book to another folder and then to the root without closing the player.
- Favorite a nested book and a root book from the player. Reorder their shortcuts, relaunch, and check that Favorites and the ordinary library each retain their order. Open a shortcut and the original row to check shared progress. Unfavorite the book and confirm it is still at its source.
- Create `Fiction/Author/Series`. Move a book with a saved position into `Series`, return to the root, and quit and reopen the app. Browse to the book and confirm it resumes at the saved position. Move it back to the library root.
- Rename a root folder and a subfolder, then open each and check its title. Use Back and confirm the new names appear in their parent lists. Quit and reopen the app, then find each folder's contents and resume a book at its saved position.
- Select three MP3s as chapters. Check the initial filename order, drag to change the order, enter a title, and import. Confirm one book appears. Listen across chapter boundaries, seek across chapters, and quit and reopen the app after pausing in the middle chapter. Confirm playback resumes there.
- After importing a locally available file, enable airplane mode and confirm playback, skips, and saved progress still work.
- Import a book and save a known listening position. Install a refreshed development build over the existing app with the same app identity and signing team, without uninstalling it. Verify the book and position remain available. Repeat after provisioning expiry when practical; ordinary update success alone does not prove the expiry scenario.
- Confirm deletion semantics before implementing the optional delete action.

## Approval record

The owner explicitly approved Swift, SwiftUI, Apple playback APIs, local file/catalog storage, and the working slice → reliability → visual polish sequence on 2026-12-10. See `docs/implementation-plan.md`. Application implementation is authorized. Device signing, physical installation, and verification depend on full Xcode and the owner's Apple account.
