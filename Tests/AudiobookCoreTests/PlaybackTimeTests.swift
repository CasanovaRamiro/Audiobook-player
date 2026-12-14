import AudiobookCore
import Testing

@Test func skipsClampToBookBounds() {
    let skip = PlaybackTime.skipInterval
    #expect(skip == 15)
    #expect(PlaybackTime.clamp(2 - skip, duration: 90) == 0)
    #expect(PlaybackTime.clamp(2 + skip, duration: 90) == 17)
    #expect(PlaybackTime.clamp(89 + skip, duration: 90) == 90)
    #expect(PlaybackTime.clamp(89 + skip, duration: nil) == 104)
    #expect(PlaybackTime.clamp(.nan, duration: 90) == 0)
}

@Test func smartResumeUsesPauseThresholdsAndClampsToStart() {
    #expect(PlaybackTime.resumePosition(90, pausedFor: 59.999) == 90)
    #expect(PlaybackTime.resumePosition(90, pausedFor: 60) == 80)
    #expect(PlaybackTime.resumePosition(90, pausedFor: 3599.999) == 80)
    #expect(PlaybackTime.resumePosition(90, pausedFor: 3600) == 60)
    #expect(PlaybackTime.resumePosition(5, pausedFor: 3600) == 0)
}
