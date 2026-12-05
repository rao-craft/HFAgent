import Foundation

/// Who can read a repository. A new one is private unless the call says `public` in this field of its own.
public enum HFVisibility: String, Codable, Sendable, CaseIterable, Hashable {
    case `private`, `public`

    public init(private isPrivate: Bool) { self = isPrivate ? .private : .public }
    public var isPrivate: Bool { self == .private }
}
