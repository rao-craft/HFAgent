import Foundation

/// The value of the access token the host holds for a call (`HF_TOKEN`), carried to the one process that signs the CLI
/// in, on its standard input, and never said: its description, debug description and mirror name it and show nothing
/// of it, and only this module reads the value.
public struct HFToken: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    /// Nil for an empty value: a host that holds nothing hands nothing.
    public init?(_ value: String?) {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        self.value = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How a sentence that said the value says it instead.
    public static let shown = "[secret \(HFSecret.token.name)]"

    public var description: String { "\(HFSecret.token.name) (withheld)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }

    /// `text` with the value, wherever it stands, replaced by `[secret HF_TOKEN]`.
    public func withheld(_ text: String) -> String { text.replacingOccurrences(of: value, with: Self.shown) }
}
