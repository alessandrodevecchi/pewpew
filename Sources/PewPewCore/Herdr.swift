import Foundation

/// A terminal as listed by `hc ls` (herdr-core).
public struct HerdrTerminal: Decodable, Equatable, Sendable {
    /// `status` arrives either as a string (`"working"`) or as an object (`{"state": "done"}`).
    public struct Status: Decodable, Equatable, Sendable {
        public let state: String?

        public init(state: String?) { self.state = state }

        public init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(String.self) {
                state = single
                return
            }
            struct Object: Decodable { let state: String? }
            state = (try? Object(from: decoder))?.state
        }
    }

    public let address: String
    public let agent: String?
    public let `where`: String?
    public let state: String?
    public let status: Status?
    public let name: String?

    public init(address: String, agent: String?, where: String?, state: String?, status: Status?, name: String?) {
        self.address = address
        self.agent = agent
        self.where = `where`
        self.state = state
        self.status = status
        self.name = name
    }

    /// A live coding agent shown in the Herdr window. Plain shells (`zsh`, `bash`) are left out.
    public var isSendTarget: Bool {
        guard state == "live", self.where != nil, let agent else { return false }
        return !["zsh", "bash", "sh", "fish"].contains(agent)
    }

    /// Menu label, for example `webapp / release notes (claude-code)`.
    public var label: String {
        let place = self.where ?? name ?? address
        if let agent { return "\(place) (\(agent))" }
        return place
    }
}

public enum HerdrParsing {
    struct List: Decodable { let terminals: [HerdrTerminal] }
    struct Status: Decodable { let agent: String? }

    /// Parses `hc ls` JSON output.
    public static func terminals(fromListJSON data: Data) -> [HerdrTerminal]? {
        (try? JSONDecoder().decode(List.self, from: data))?.terminals
    }

    /// Parses `herdr-app status` JSON output and returns the focused agent's terminal.
    public static func focusedAgent(fromStatusJSON data: Data) -> String? {
        guard let agent = (try? JSONDecoder().decode(Status.self, from: data))?.agent, !agent.isEmpty else {
            return nil
        }
        return agent
    }

    /// Send targets sorted with the focused agent first, then by label.
    public static func sendTargets(_ terminals: [HerdrTerminal], focused: String?) -> [HerdrTerminal] {
        terminals.filter(\.isSendTarget).sorted { a, b in
            if a.address == focused { return true }
            if b.address == focused { return false }
            return a.label.localizedStandardCompare(b.label) == .orderedAscending
        }
    }
}
