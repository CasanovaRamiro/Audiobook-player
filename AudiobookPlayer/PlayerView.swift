import AudiobookCore
import Foundation
import SwiftUI

struct PlayerView: View {
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let book = playback.selection.book {
                        Image(systemName: "book.closed")
                            .font(.system(size: 56))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text(book.title)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                    }

                    switch playback.selection {
                    case .none:
                        EmptyView()
                    case .loading:
                        ProgressView("Opening audiobook…")
                    case .ready:
                        progress
                        controls
                        if let issue = playback.issue {
                            Text(issue)
                                .foregroundStyle(.red)
                        }
                    case .failed(_, let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                .padding(24)
            }
            .navigationTitle("Player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var progress: some View {
        VStack(spacing: 8) {
            if let duration = playback.duration {
                ProgressView(value: playback.position, total: duration)
                    .accessibilityLabel("Listening position")
                    .accessibilityValue("\(audiobookTime(playback.position)) of \(audiobookTime(duration))")
            }
            HStack {
                Text(audiobookTime(playback.position))
                Spacer()
                if let duration = playback.duration {
                    Text(audiobookTime(duration))
                }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(playback.duration != nil)
        }
    }

    private var controls: some View {
        HStack(spacing: 24) {
            Button {
                playback.skip(by: -PlaybackTime.skipInterval)
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Back 15 seconds")

            Button {
                playback.togglePlayback()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

            Button {
                playback.skip(by: PlaybackTime.skipInterval)
            } label: {
                Image(systemName: "goforward.15")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Forward 15 seconds")
        }
    }
}

func audiobookTime(_ seconds: TimeInterval) -> String {
    let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
    return Duration.seconds(seconds).formatted(.time(pattern: pattern))
}
