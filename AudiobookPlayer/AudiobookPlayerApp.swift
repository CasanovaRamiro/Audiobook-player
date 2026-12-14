import AudiobookCore
import Foundation
import SwiftUI

@main
@MainActor
struct AudiobookPlayerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appAppearance") private var appearance: AppAppearance = .system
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
            LibraryView(library: library, playback: playback, appearance: $appearance)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { playback.saveProgress() }
                    if phase == .active { playback.expireSleepTimerIfNeeded() }
                }
        }
    }
}

enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
