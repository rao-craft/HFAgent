import Foundation

/// The phase of a host's work a call is made in, by the names Granite gives them. The core keeps its own copy so it
/// needs no Granite: the agent maps one to the other by name.
public enum HFMoment: String, Codable, Sendable, CaseIterable, Hashable {
    /// The host gathers what an answer or a plan will stand on: nothing may change.
    case sourcing
    /// A plan is being written: nothing may change.
    case strategizing
    /// The work is being done.
    case craft
    /// The work is being checked.
    case test

    /// Whether a call made now may change the hub or this Mac.
    public var changes: Bool { self == .craft || self == .test }

    /// How a refusal and a note name the moment.
    public var said: String {
        switch self {
        case .sourcing: return "while the turn gathers what it stands on (sourcing)"
        case .strategizing: return "while the plan is written (strategizing)"
        case .craft: return "while the work is done (craft)"
        case .test: return "while the work is checked (test)"
        }
    }
}
