import Foundation
import Testing
@testable import ScreenshotterCore

@Suite struct HerdrTests {
    // Shape of real `hc ls` output, trimmed.
    let listJSON = Data("""
    {"hidden_finished":4,"terminals":[
      {"address":"t6","agent":"zsh","cwd":"/x","state":"live","turn":2,"where":"gitlab / review board"},
      {"address":"t2d","agent":"claude-code","cwd":"/x","state":"live","status":"working","turn":12,"where":"gitlab / 1"},
      {"address":"t3c","agent":"claude-code","cwd":"/x","state":"live","status":{"state":"done"},"turn":2,"where":"gitlab / release notes"},
      {"address":"t9","agent":"claude-code","cwd":"/x","state":"finished","where":"old / 1"},
      {"address":"t27","agent":"claude-code","cwd":"/x","name":"salvia-ai","state":"live","status":"done"}
    ]}
    """.utf8)

    @Test func parsesListAndIgnoresUnknownStatusShapes() throws {
        // `status` is sometimes a string and sometimes an object; both decode.
        let terminals = try #require(HerdrParsing.terminals(fromListJSON: listJSON))
        #expect(terminals.count == 5)
        #expect(terminals[1].status?.state == "working")
        #expect(terminals[2].status?.state == "done")
        #expect(terminals[0].status == nil)
    }

    @Test func statusGivesFocusedAgent() {
        let json = Data(#"{"zoom":1.0,"agent":"t3j","errors":[]}"#.utf8)
        #expect(HerdrParsing.focusedAgent(fromStatusJSON: json) == "t3j")
        #expect(HerdrParsing.focusedAgent(fromStatusJSON: Data(#"{"agent":null}"#.utf8)) == nil)
        #expect(HerdrParsing.focusedAgent(fromStatusJSON: Data("not json".utf8)) == nil)
    }

    @Test func sendTargetsSkipShellsFinishedAndHidden() {
        let terminals = [
            HerdrTerminal(address: "t6", agent: "zsh", where: "gitlab / review", state: "live", status: nil, name: nil),
            HerdrTerminal(address: "t2d", agent: "claude-code", where: "gitlab / 1", state: "live", status: nil, name: nil),
            HerdrTerminal(address: "t3c", agent: "claude-code", where: "gitlab / release", state: "live", status: nil, name: nil),
            HerdrTerminal(address: "t9", agent: "claude-code", where: "old / 1", state: "finished", status: nil, name: nil),
            HerdrTerminal(address: "t27", agent: "claude-code", where: nil, state: "live", status: nil, name: "bg"),
        ]
        let targets = HerdrParsing.sendTargets(terminals, focused: "t3c")
        #expect(targets.map(\.address) == ["t3c", "t2d"])
        #expect(targets.first?.label == "gitlab / release (claude-code)")
    }
}
