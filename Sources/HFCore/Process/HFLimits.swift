import Foundation

/// How long each kind of command may take, and where a folder becomes a large one. A command that does not answer in
/// its time is ended and refused: a `whoami` and a list call have both hung for good, and an agent must not.
public struct HFLimits: Sendable, Equatable {
    /// A read of the hub's records: who is signed in, a repository's record, a list.
    public var look: Double
    /// A small write: create, settings, move, delete, a card.
    public var act: Double
    /// A transfer's floor, and the slowest link it is given time for.
    public var transfer: Double
    public var bytesPerSecond: Double
    /// A folder this big, or with this many files, goes up by `hf upload-large-folder`: resumable, in several commits.
    public var largeBytes: Int64
    public var largeFiles: Int

    public init(look: Double = 45, act: Double = 120, transfer: Double = 300, bytesPerSecond: Double = 500_000,
                largeBytes: Int64 = 5_000_000_000, largeFiles: Int = 1_000) {
        self.look = look; self.act = act; self.transfer = transfer; self.bytesPerSecond = bytesPerSecond
        self.largeBytes = largeBytes; self.largeFiles = largeFiles
    }

    public static let standard = HFLimits()

    /// The time a transfer of `bytes` is given: the floor, and a second for every half megabyte.
    public func transferSeconds(bytes: Int64) -> Double { transfer + Double(bytes) / bytesPerSecond }

    public func isLarge(bytes: Int64, files: Int) -> Bool { bytes >= largeBytes || files >= largeFiles }
}

/// A client's version, as `hf version` prints it.
public struct HFVersion: Sendable, Equatable, Comparable, CustomStringConvertible {
    public var parts: [Int]

    public init(_ parts: [Int]) { self.parts = parts }

    /// The first `1.9.0` in a text.
    public init?(_ text: String) {
        guard let range = text.range(of: #"\d+\.\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        parts = text[range].split(separator: ".").compactMap { Int($0) }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (left: HFVersion, right: HFVersion) -> Bool {
        for index in 0..<max(left.parts.count, right.parts.count) {
            let (a, b) = (index < left.parts.count ? left.parts[index] : 0, index < right.parts.count ? right.parts[index] : 0)
            if a != b { return a < b }
        }
        return false
    }

    /// The first client whose large-folder upload goes over the hub's chunked storage and resumes: an older one has
    /// hung on a large upload.
    public static let largeUpload = HFVersion([1, 0, 0])
}
