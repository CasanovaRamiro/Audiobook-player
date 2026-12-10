import AudiobookCore
import Foundation
import SwiftUI

@main
@MainActor
struct AudiobookPlayerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: LibraryStore
    @State private var playback: PlaybackController

    init() {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("AudiobookPlayer")
        let library = LibraryStore(directory: directory)
        _library = State(initialValue: library)
        _playback = State(initialValue: PlaybackController(library: library))
    }

    var body: some Scene {
        WindowGroup {
            LibraryView(library: library, playback: playback)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { playback.saveProgress() }
                }
        }
    }
}
