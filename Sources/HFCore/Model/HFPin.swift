import Foundation

/// A package installed in the Python `setup` installs with, and what it requires of another package, as pip writes a
/// requirement: what an update in place may leave it without.
public struct HFPin: Sendable, Equatable {
    /// The package, as pip names it: `transformers`.
    public var name: String
    /// Its installed version.
    public var version: String
    /// The requirement it holds, markers left out: `huggingface-hub<1.0,>=0.34.0`.
    public var wants: String

    public init(name: String, version: String, wants: String) { self.name = name; self.version = version; self.wants = wants }

    /// The line that puts back what it wants in `python`: pip installing the requirement it holds.
    public func putBack(python: String) -> String { "\(python) -m pip install '\(wants)'" }
}
