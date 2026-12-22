import Foundation
import Testing
@testable import NotchCore

@Suite("Meeting notes")
struct MeetingNotesTests {
    let reply = """
    <meetings_data count="2">
    <meeting id="not_1" title="Plan &amp; &quot;scope&quot;" meeting_at="2026-01-05T08:00:00+00:00" created_at="2026-01-05T08:00:55+00:00">
    <summary>
    ### Next steps

    - **Send the deck** (Sam)
      - Before Friday
    That's all, 3 &lt; 5
    </summary>
    </meeting>
    <meeting id="not_2" title="" created_at="2026-01-04T08:00:55.123+00:00">
    </meeting>
    </meetings_data>
    """

    @Test func readsTheList() {
        let list = MeetingNote.list(from: reply)
        #expect(list.map(\.id) == ["not_1", "not_2"])
        #expect(list.map(\.title) == ["Plan & \"scope\"", "Untitled meeting"])
        #expect(list[0].date == Date(timeIntervalSince1970: 1_767_600_000))
        #expect(MeetingNote.list(from: "nothing").isEmpty)
    }

    @Test func readsTheSummary() {
        #expect(MeetingNote.lines(from: reply) == [
            NoteLine(.heading, "Next steps"), NoteLine(.bullet(level: 0), "Send the deck (Sam)"),
            NoteLine(.bullet(level: 1), "Before Friday"), NoteLine(.text, "That's all, 3 < 5"),
        ])
        #expect(MeetingNote.lines(from: "<summary>cut off").isEmpty)
    }

    @Test func readsBothReplyShapes() throws {
        let json = #"{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"hi"}]}}"#
        #expect(try MCPReply.text(from: Data(json.utf8), id: 2) == "hi")
        #expect(try MCPReply.text(from: Data("event: message\ndata: {\"id\":1}\n\ndata: \(json)\n\n".utf8), id: 2) == "hi")
        #expect(throws: MCPReply.Failure.self) { try MCPReply.text(from: Data(json.utf8), id: 3) }
        #expect(throws: MCPReply.Failure(message: "no")) { try MCPReply.text(from: Data(#"{"id":2,"error":{"message":"no"}}"#.utf8), id: 2) }
    }
}
