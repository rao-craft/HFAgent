import Foundation

/// One file of a local folder, as an upload would send it.
public struct LocalFile: Sendable, Equatable {
    /// Its path under the folder, with `/` between its parts: its name on the hub.
    public var path: String
    public var url: URL
    public var size: Int64

    public init(path: String, url: URL, size: Int64) { self.path = path; self.url = url; self.size = size }
}

/// A folder read for an upload or a check: the files that would go, and the ones left out by name.
public struct LocalWalk: Sendable, Equatable {
    public var files: [LocalFile]
    /// What macOS leaves beside real files (`._*`, `.DS_Store`): never sent, and said so.
    public var leftOut: [String]

    public var bytes: Int64 { files.reduce(0) { $0 + $1.size } }
}

/// Reads a local folder the way the hub's own upload does, less what macOS leaves in it.
public enum LocalFiles {
    /// Whether a file's name is one macOS wrote: the double of a file on a foreign disk, or Finder's notes on a folder.
    public static func isLeftOut(_ name: String) -> Bool { name.hasPrefix("._") || name == ".DS_Store" }

    /// Whether a path is the hub tools' own: a git folder, or the bookkeeping a download leaves in the folder it fills.
    /// The CLI skips both by itself; they are no part of what a folder holds.
    static func isTools(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        if parts.contains(".git") { return true }
        return path.hasPrefix(".cache/huggingface/") || path.contains("/.cache/huggingface/") || path == ".cache/huggingface"
    }

    /// Whether a path matches a pattern as the CLI's `--include` does: shell wildcards over the whole path, `*`
    /// crossing folders, and a pattern that ends in `/` taking everything under it.
    public static func matches(_ path: String, _ pattern: String) -> Bool {
        let whole = pattern.hasSuffix("/") ? pattern + "*" : pattern
        return fnmatch(whole, path, 0) == 0
    }

    public static func wanted(_ path: String, only patterns: [String]) -> Bool {
        patterns.isEmpty || patterns.contains { matches(path, $0) }
    }

    /// A folder's files, sorted by path. A single file is a walk of one.
    public static func walk(_ root: URL, only patterns: [String] = []) throws -> LocalWalk {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder) else {
            throw HFError.call("\(root.path) is not on this Mac. Give `path` as a file or folder that exists.")
        }
        if !isFolder.boolValue {
            let name = root.lastPathComponent
            if isLeftOut(name) { return LocalWalk(files: [], leftOut: [name]) }
            return LocalWalk(files: [LocalFile(path: name, url: root, size: size(of: root))], leftOut: [])
        }
        var files: [LocalFile] = []
        var leftOut: [String] = []
        for path in try list(root) {
            if isTools(path) { continue }
            let url = root.appendingPathComponent(path)
            if isLeftOut(url.lastPathComponent) { leftOut.append(path); continue }
            guard wanted(path, only: patterns) else { continue }
            files.append(LocalFile(path: path, url: url, size: size(of: url)))
        }
        return LocalWalk(files: files.sorted { $0.path < $1.path }, leftOut: leftOut.sorted())
    }

    /// Every file under a folder, by its path under it, read from the folder itself. Foundation's own listing hides
    /// the `._*` doubles macOS writes beside files; the CLI's does not, so this one must see them to say they were
    /// left out. A link to a file is the file (the CLI sends its bytes); a link to a folder is not followed.
    public static func list(_ root: URL) throws -> [String] {
        var found: [String] = []
        func descend(_ folder: String, _ prefix: String) throws {
            guard let handle = opendir(folder) else {
                if prefix.isEmpty { throw HFError.call("\(folder) could not be read. Check that the folder may be read, then call again.") }
                return
            }
            defer { closedir(handle) }
            while let entry = readdir(handle) {
                let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                    pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
                }
                if name == "." || name == ".." { continue }
                let path = prefix.isEmpty ? name : prefix + "/" + name
                let full = folder + "/" + name
                var linked = stat(), itself = stat()
                guard lstat(full, &itself) == 0, stat(full, &linked) == 0 else { continue }
                if linked.st_mode & S_IFMT == S_IFDIR {
                    if itself.st_mode & S_IFMT == S_IFLNK || name == ".git" { continue }
                    try descend(full, path)
                } else if linked.st_mode & S_IFMT == S_IFREG {
                    found.append(path)
                }
            }
        }
        try descend(root.path, "")
        return found.sorted()
    }

    static func size(of url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
