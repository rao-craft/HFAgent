import Foundation

/// What a call can name. The first six only look, in any phase; the rest change the hub or this Mac, so they run only
/// where a host's work may change things, and the last three only on the person's own words. `setup` and `login` make
/// the CLI ready on this Mac: installed, and signed in.
public enum HFAction: String, Codable, Sendable, CaseIterable, Hashable {
    /// Who is signed in, and the organizations they may publish to. Nothing of the token.
    case whoami
    /// A repository's record: license, gating, commit, remote code, pickle files, every file with its size and hash.
    case show
    /// Whether a repository is there.
    case exists
    /// An owner's repositories, each with its visibility and size.
    case list
    /// Repositories that match words.
    case search
    /// A local folder against a repository: every file's size and hash.
    case verify
    /// The `hf` CLI installed or updated on this Mac with pip, read back by its version.
    case setup
    /// The CLI signed in with the token the host holds (`HF_TOKEN`), read back by `hf auth whoami`; with none held, the
    /// answer asks the person to enter one.
    case login
    /// A new repository: private unless the call says public, refused when the name is taken.
    case create
    /// A repository's files at one commit, into a folder of this Mac.
    case download
    /// Files or a folder into a repository, read back by hash.
    case upload
    /// The card (README.md) alone, on its parent commit, so no other file is written over.
    case card
    /// A pinned source copied into the owner's namespace.
    case mirror
    /// Public or private. On the person's words only.
    case visibility
    /// A new name. On the person's words only.
    case rename
    /// The repository removed. On the person's words only.
    case delete

    /// Whether the action changes the hub or writes on this Mac: such a call is refused where nothing may change.
    public var acts: Bool {
        switch self {
        case .whoami, .show, .exists, .list, .search, .verify: return false
        case .setup, .login, .create, .download, .upload, .card, .mirror, .visibility, .rename, .delete: return true
        }
    }

    /// Whether the action makes the CLI ready on this Mac (installed, signed in) rather than working on the hub: it asks
    /// no one who is signed in first, and what it changes is this Mac.
    public var readies: Bool { self == .setup || self == .login }

    /// Whether the action runs only when the person's own message asks for it.
    public var needsWord: Bool { self == .visibility || self == .rename || self == .delete }

    public static let looks: [HFAction] = allCases.filter { !$0.acts }
}
