import AudiobookCore
import Testing

struct ChapterSuggestionTests {
    @Test func reviewKeepsUnresolvedRowsAndRequiresConfirmationOfTheCurrentValues() {
        let response = "```text\r\n0:30 | Part | source A\r\n30.0 | Part | source B\r\n"
            + "1:00 | Part | source C\r\n| Missing time | source D\r\n incomplete line \r\n"
            + "2:00 | Too late |\r\n90 | Last chapter |\r\n```"
        let suggestions = ChapterSuggestion.parse(response)
        #expect(suggestions.count == 7)
        guard suggestions.count == 7 else { return }
        #expect(suggestions[3].source == "source D")
        #expect(suggestions[4].unparsedLine == " incomplete line ")

        let confirmed = Set(suggestions)
        let existing = Book.ChapterMarker(title: "Old chapter", start: 60)
        let review = ChapterSuggestionReview(suggestions, confirmed: confirmed, duration: 120, keeping: [existing])
        #expect(review.rows.map(\.status) == [
            .duplicateStart, .duplicateStart, .existingStart, .untimed, .malformed, .outOfRange, .ready(90),
        ])

        let edited = ChapterSuggestion(id: suggestions[6].id, timestamp: "91", title: "Last chapter", source: "")
        let nextReview = ChapterSuggestionReview([suggestions[0], edited], confirmed: confirmed, duration: 120)
        #expect(nextReview.rows.map(\.status) == [.ready(30), .unconfirmed])
    }
}
