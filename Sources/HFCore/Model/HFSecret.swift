import Foundation

/// A secret the agent may ask the person to enter into its host, by name: what it is for and where a person makes
/// one. Never a value: the value rides the host's offer to one call (`HFToken`).
public struct HFSecret: Sendable, Equatable, Hashable {
    /// Its name, as an environment variable is named.
    public var name: String
    /// What it is for, in a sentence a host may show the person.
    public var why: String
    /// The page where a person makes one.
    public var url: String

    public init(name: String, why: String, url: String) { self.name = name; self.why = why; self.url = url }

    /// A Hugging Face access token with write access: what `login` signs the CLI in with.
    public static let token = HFSecret(
        name: "HF_TOKEN",
        why: "a Hugging Face access token that signs the `hf` CLI in on this Mac; it needs the write scope to create, upload, mirror and change repositories (a read token only looks)",
        url: "https://huggingface.co/settings/tokens")
}
