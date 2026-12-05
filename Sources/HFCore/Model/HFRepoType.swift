import Foundation

/// The three kinds of repository the hub keeps.
public enum HFRepoType: String, Codable, Sendable, CaseIterable, Hashable {
    case model, dataset, space

    /// The part of an address before the owner: nothing for a model, `datasets/`, `spaces/`.
    public var prefix: String {
        switch self {
        case .model: return ""
        case .dataset: return "datasets/"
        case .space: return "spaces/"
        }
    }
}
