import Foundation

/// A field a call gives, by its name in the agent's input: what an action reads, and what it cannot do without
/// (`HFAction.reads`, `required`). The host's own (its folder, the person's words, the phase, the token) are none.
public enum HFField: String, CaseIterable, Sendable, Hashable {
    case repo, owner, name, type, visibility, path, into, revision, message, files, source, query, to
}
