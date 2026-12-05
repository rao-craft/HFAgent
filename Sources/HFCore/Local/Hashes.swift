import CryptoKit
import Foundation

/// A local file's two hashes, read in one pass: its SHA-256, and the id git gives its bytes.
///
/// The hub states a SHA-256 only for a file it keeps in LFS (weights, archives); for a small text file it states the
/// git blob id, which is the SHA-1 of `blob <size>\0` and the bytes. Either is a hash of the whole file, so a read
/// back compares the one the hub states.
public struct Hashes: Sendable, Equatable {
    public var size: Int64
    public var sha256: String
    public var blob: String

    public init(size: Int64, sha256: String, blob: String) { self.size = size; self.sha256 = sha256; self.blob = blob }

    public static func of(_ url: URL) throws -> Hashes {
        let file = url.resolvingSymlinksInPath()
        guard let handle = FileHandle(forReadingAtPath: file.path) else {
            throw HFError.call("\(url.path) could not be read. Check that the file is there and may be read, then call again.")
        }
        defer { try? handle.close() }
        let size = LocalFiles.size(of: file)
        var sha256 = SHA256()
        var blob = Insecure.SHA1()
        blob.update(data: Data("blob \(size)\u{0}".utf8))
        var read: Int64 = 0
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            sha256.update(data: chunk)
            blob.update(data: chunk)
            read += Int64(chunk.count)
        }
        // A file that grew or shrank while it was read has no hash worth the name.
        guard read == size else {
            throw HFError.call("\(url.path) changed while it was read (\(size) bytes, then \(read)). Something is still writing it: call again when it is done.")
        }
        return Hashes(size: size, sha256: hex(sha256.finalize()), blob: hex(blob.finalize()))
    }

    public static func of(_ data: Data) -> Hashes {
        var blob = Insecure.SHA1()
        blob.update(data: Data("blob \(data.count)\u{0}".utf8))
        blob.update(data: data)
        return Hashes(size: Int64(data.count), sha256: hex(SHA256.hash(data: data)), blob: hex(blob.finalize()))
    }

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 { digest.map { String(format: "%02x", $0) }.joined() }

    /// Whether the hub's file is these bytes: one size, and the hash the hub states for it. A file the hub states no
    /// hash for is not counted as matching.
    public func matches(_ file: HubFile) -> Bool {
        guard file.size == size else { return false }
        if let stated = file.sha256 { return stated.lowercased() == sha256 }
        if let stated = file.blob { return stated.lowercased() == blob }
        return false
    }
}
