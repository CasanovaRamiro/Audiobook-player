import AudiobookCore
import Testing

struct BookMetadataTests {
    @Test func acceptsPlainAndFencedMetadataWithMissingFields() throws {
        let plain = #"""
            {"title":" A Book ", "author":null, "series":"  ", "description":"Line one.\nLine two."}
            """#
        let expected = BookMetadata(title: "A Book", description: "Line one.\nLine two.")
        #expect(try BookMetadata.parseResponse(plain) == expected)
        #expect(try BookMetadata.parseResponse("```json\r\n\(plain)\r\n```") == expected)
    }

    @Test func rejectsMalformedResponsesAndNontextValues() {
        for response in ["here is some metadata", "[]", #"{"author":["Writer"]}"#, #"{"title":"Book""#] {
            #expect(throws: (any Error).self) { try BookMetadata.parseResponse(response) }
        }
    }
}
